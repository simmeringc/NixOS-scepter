# Silence every audio sink while the lock screen is up, and hand back the ones this module
# silenced when it comes down.
#
# The lock is Noctalia's (Modules/LockScreen/LockScreen.qml), raised by the idle timer in
# noctalia-idle.nix, by Mod+Shift+L, or by lockOnSuspend. It draws through
# ext-session-lock-v1, so niri hides every other surface behind it, notification popups
# included - but nothing on that path touches PipeWire, so music, video and game audio keep
# playing to a locked machine. This module is the audio half of that lock.
#
# The trigger is Noctalia's own lock/unlock hook pair (Services/Control/HooksService.qml),
# which fires on the lock screen's active transition whatever raised it: one pair of
# commands covers the idle lock, the keybind and the suspend lock. `hooks.enabled` gates
# every hook at once, which is why it is declared here; the other hook slots stay
# app-managed and empty. Same jq MERGE shape as noctalia-idle.nix and noctalia-clock.nix,
# and for the same reason - settings.json is Noctalia's own file and no IPC verb reaches
# the hooks block, so the reproducible path is to preserve every other key and write
# atomically. The repo wins on every login: change the hooks here, not in Noctalia's Hooks
# settings panel.
#
# Mute rather than pause: pausing needs a per-player protocol (MPRIS reaches media apps,
# nothing reaches a game or a browser tab that never announced itself), while a muted sink
# is silent for everything routed through it.
#
# Every sink is muted, Sunshine's virtual sinks included, read from pw-dump at lock time.
# A sink that appears WHILE locked - a headset pairing, a monitor waking - is NOT muted:
# the hook fires once, this is not a policy the graph enforces.
#
# Restore is by node.name, and only for the sinks that were audible when the lock came up,
# so a sink muted by hand stays muted through a lock cycle. Names, because wpctl/pw ids are
# graph-lifetime and a device that re-plugs comes back under a different number. The record
# lives in $XDG_RUNTIME_DIR (tmpfs, gone with the session), and the sync unit runs `restore`
# before it writes settings: if the shell dies while locked, the next shell start gives the
# sound back instead of leaving the machine mute with nothing left to say why.
#
# Gated on the niri desktop; the osConfig read uses an `or` default for the standalone Home
# Manager path.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # wpctl is the control plane for every volume action on this workspace
      # (device-manager.nix: canonical tools, never reimplementations), but it prints for
      # humans. pw-dump is the same graph as JSON, so the sink list and each sink's current
      # mute state come from there and only the set-mute call goes through wpctl.
      lockMute = pkgs.writeShellApplication {
        name = "noctalia-lock-mute";
        runtimeInputs = [
          pkgs.pipewire # pw-dump
          pkgs.wireplumber # wpctl
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          state_dir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/noctalia-lock-mute"
          state="$state_dir/silenced"

          sinks() {
            pw-dump 2>/dev/null | jq -c '[.[]
              | select(.type == "PipeWire:Interface:Node")
              | select(.info.props["media.class"] == "Audio/Sink")
              | { id: .id, name: .info.props["node.name"], mute: (.info.params.Props[0].mute // false) }]'
          }

          case "''${1:-}" in
            mute)
              graph="$(sinks)"
              # No graph means PipeWire is not answering: nothing to mute, nothing to record.
              [ -n "$graph" ] && [ "$graph" != "[]" ] || exit 0
              mkdir -p "$state_dir"

              audible="$(printf '%s' "$graph" | jq -r '.[] | select(.mute == false) | .name')"
              if [ -n "$audible" ]; then
                # Union with any earlier record. A second lock without an unlock between
                # them sees those sinks already muted and would otherwise forget them.
                tmp="$(mktemp "$state.XXXXXX")"
                {
                  printf '%s\n' "$audible"
                  if [ -f "$state" ]; then cat "$state"; fi
                } | sort -u > "$tmp"
                mv "$tmp" "$state"
              fi

              printf '%s' "$graph" | jq -r '.[] | select(.mute == false) | .id' | while read -r id; do
                wpctl set-mute "$id" 1 || true
              done
              ;;
            restore)
              [ -f "$state" ] || exit 0
              graph="$(sinks)"
              # Keep the record when the graph is unreadable, or the sinks stay muted with
              # no way left to tell which ones this module owns.
              [ -n "$graph" ] && [ "$graph" != "[]" ] || exit 0

              while read -r name; do
                [ -n "$name" ] || continue
                id="$(printf '%s' "$graph" | jq -r --arg n "$name" '[.[] | select(.name == $n) | .id] | first // empty')"
                [ -n "$id" ] || continue
                wpctl set-mute "$id" 0 || true
              done < "$state"

              rm -f "''${state:?}"
              rmdir "$state_dir" 2>/dev/null || true
              ;;
            *)
              echo "usage: noctalia-lock-mute mute|restore" >&2
              exit 2
              ;;
          esac
        '';
      };

      hooks = {
        enabled = true;
        screenLock = "${lockMute}/bin/noctalia-lock-mute mute";
        screenUnlock = "${lockMute}/bin/noctalia-lock-mute restore";
      };

      setNoctaliaLockMute = pkgs.writeShellApplication {
        name = "noctalia-set-lock-mute";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          hooks='${builtins.toJSON hooks}'
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq --argjson hooks "$hooks" -r '
                     .hooks as $cur
                     | $hooks | to_entries | all(.[]; $cur[.key] == .value)' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson hooks "$hooks" '.hooks = ((.hooks // {}) + $hooks)' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                exit 0
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        systemd.user.services.noctalia-lock-mute = {
          Unit = {
            Description = "Mute audio while the Noctalia lock screen is up (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            # Recovery first: a shell that died while locked left the sinks muted.
            ExecStartPre = "${lockMute}/bin/noctalia-lock-mute restore";
            ExecStart = "${setNoctaliaLockMute}/bin/noctalia-set-lock-mute";
          };
        };
      };
    };
}
