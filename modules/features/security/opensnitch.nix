# OpenSnitch: application-level outbound firewall (endpoint security plan Part 1,
# Layer 3 / Phase 3). The LuLu equivalent: it attributes outbound connections to the
# process that made them and can prompt/allow/deny per app. Here it runs as VISIBILITY,
# not enforcement (Layer 3 principle): Linux has no app identity, so an allowed binary
# is an open proxy; the value is seeing the surprise phone-home, not building a boundary.
# Cross-layer per README.md §5.3: the daemon is system, the UI is a user service.
#
# Fail-OPEN on purpose (DefaultAction = allow), with one load-bearing subtlety: while a
# GUI is connected the daemon ADOPTS THE GUI'S default action, so the value set below
# only holds while no window is open. The opensnitch-gui wrapper in the Home Manager
# half pins the GUI to allow for exactly this reason. Without it, opening the window
# turns this host fail-closed and prompts nobody answers become real blocks.
#
# `my.security.opensnitch.mode` picks the posture. "log-only" declares a catch-all allow
# rule so the daemon always has an answer and never asks, and leaves the tray out of
# autostart; opening the window is then safe and shows a pure event log. "prompt" drops the
# catch-all and autostarts the tray, so unmatched connections ask. The asymmetry worth
# knowing: autostart is not what governs prompting. The daemon asks whatever GUI is
# connected however it got there, so it is the catch-all rule, not the absence of a window,
# that keeps log-only quiet.
#
# ProcMonitorMethod = proc, deliberately: the eBPF backend the research preferred needs
# a kernel-matched probe module, which cannot be verified unattended; a mismatch makes
# the daemon fail to start. proc has no kernel-module dependency and reliably attributes
# most connections. Switch to "ebpf" as a live tune-up once confirmed loading on this
# kernel (a one-line change here).
{
  flake.modules.nixos.opensnitch =
    { config, lib, ... }:
    let
      cfg = config.my.security.opensnitch;

      # Every rule needs a `created` the daemon can parse, or it warns twice per rule per
      # reload and re-derives the value anyway. Left unset that is the loudest thing in the
      # daemon's journal by an order of magnitude, which on a host running an execve
      # flight recorder costs real evidence retention. The value is only ever "when this
      # rule was declared", so a fixed RFC3339 stamp is the honest answer; the daemon
      # requires the field, it is not history kept in the config (README.md §6.1).
      declaredAt = "2026-08-11T00:00:00Z";
    in
    {
      options.my.security.opensnitch = {
        enable = lib.mkEnableOption "OpenSnitch application firewall (visibility mode, fail-open)";
        mode = lib.mkOption {
          type = lib.types.enum [
            "prompt"
            "log-only"
          ];
          default = "prompt";
          description = ''
            Posture. "prompt" autostarts the tray UI and lets unmatched connections ask
            (LuLu-style). "log-only" declares a catch-all allow rule so nothing is ever
            unmatched and nothing prompts, and does not autostart the tray; run
            `opensnitch-gui` when you want to read the event log. Prefer this until the
            log has shown what normal traffic looks like: it is visibility with no way
            to block, which is the honest description of what OpenSnitch buys on Linux.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        services.opensnitch = {
          enable = true;
          settings = {
            DefaultAction = "allow"; # fail-open; a connected GUI overrides this (see header)
            DefaultDuration = "until restart"; # session-scoped decisions while soaking
            ProcMonitorMethod = "proc"; # no kernel-module dependency (see header); ebpf is the tune-up
            Firewall = "iptables"; # match the system firewall backend (networking.firewall)
          };
          rules = {
            # Allow all loopback traffic silently, so internal services (immich talking to
            # itself on ::1, dev servers on 127.0.0.1, backrest on localhost, ...) never
            # trigger a prompt. This is what makes it behave like LuLu did on macOS, which
            # prompts on outbound INTERNET, not on localhost. precedence so it wins before
            # any prompt fires. Matches IPv4 loopback (127/8), ::1, and v4-mapped loopback.
            "000-allow-loopback" = {
              name = "000-allow-loopback";
              enabled = true;
              action = "allow";
              duration = "always";
              precedence = true;
              created = declaredAt;
              operator = {
                type = "regexp";
                sensitive = false;
                operand = "dest.ip";
                data = "^(127\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}|::1|::ffff:127\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3})$";
              };
            };
          }
          // lib.optionalAttrs (cfg.mode == "log-only") {
            # What makes log-only mean what it says. The daemon only asks the GUI about
            # connections no rule matched, so a catch-all gives it an answer every time and
            # nothing ever prompts. Without this, opening the window turns the host
            # interactive again, which is the opposite of observing. Every connection is
            # still recorded: the events view logs what a rule allowed, it is not limited
            # to prompts. Switching to mode = "prompt" removes it and hands decisions back.
            #
            # Deliberately NOT precedence, which is what leaves room above it: a deny added
            # later with precedence = true is evaluated first and wins, so single apps can
            # be blocked without leaving observe mode. Do give such a rule precedence
            # rather than trusting the 999 prefix to sort it last — the ordering of two
            # non-precedence rules is not something this repo has verified.
            "999-observe-allow-all" = {
              name = "999-observe-allow-all";
              enabled = true;
              action = "allow";
              duration = "always";
              precedence = false;
              created = declaredAt;
              operator = {
                type = "regexp";
                sensitive = false;
                operand = "dest.ip"; # every connection has one, so this matches all of them
                data = ".*";
              };
            };
          };
          # In prompt mode the remaining prompts are real outbound INTERNET connections from
          # apps with no rule yet: the LuLu experience. Allow each app once and they go quiet.
          # Add more declared rules here (e.g. an early allow for the browser's QUIC/UDP to
          # dodge the interception throughput ceiling) as the event log shows the real traffic.
        };
      };
    };

  flake.modules.homeManager.opensnitch =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      enabled = (osConfig.my.security.opensnitch.enable or false) && osConfig.my.roles.graphical;
      autostart = (osConfig.my.security.opensnitch.mode or "prompt") == "prompt";

      # Every launch of the GUI goes through this, because launching the GUI is what makes
      # the daemon interactive. It pins the one setting that must not drift and works
      # around two display quirks that are individually survivable and jointly not.
      opensnitch-gui = pkgs.writeShellApplication {
        name = "opensnitch-gui";
        runtimeInputs = with pkgs; [
          opensnitch-ui
          coreutils
          findutils
          gawk
          gnugrep
          jq
          systemd # busctl, to open the window through its tray item
        ];
        text = ''
          # A connected GUI overwrites the daemon's DefaultAction with its own setting
          # (opensnitch service.py, _overwrite_nodes_config). A GUI defaulting to deny
          # therefore turns the fail-open daemon fail-closed for as long as the window is
          # open, and prompts that time out unanswered become blocks. Pin the GUI to allow
          # (ACTION_ALLOW_IDX = 1). Only this key is pinned: the rest of settings.conf is
          # app-managed state (window geometry, column widths), so rewrite in place rather
          # than owning the file (README.md §6.3).
          conf="''${XDG_CONFIG_HOME:-$HOME/.config}/opensnitch/settings.conf"
          mkdir -p "$(dirname "$conf")"
          [ -e "$conf" ] || : > "$conf"
          awk '
            /^\[global\][[:space:]]*$/ { print; print "default_action=1"; insec = 1; seen = 1; next }
            /^\[/                                   { insec = 0; print; next }
            insec && /^default_action[[:space:]]*=/ { next }
                                                    { print }
            END { if (!seen) { print "[global]"; print "default_action=1" } }
          ' "$conf" > "$conf.tmp" && mv "$conf.tmp" "$conf"

          # Qt renders at native pixels under xwayland-satellite, so on a scaled output
          # every widget lands at 1/scale. Take the scale from niri. Virtual-* is skipped
          # deliberately: the vkms parking output is not a real display and its scale of
          # 1.0 would win the comparison and shrink the UI again.
          if [ -z "''${NIRI_SOCKET:-}" ]; then
            NIRI_SOCKET=$(find "/run/user/$(id -u)" -maxdepth 1 -name 'niri.*.sock' -print -quit 2>/dev/null || true)
            export NIRI_SOCKET
          fi
          scale=1
          if [ -n "''${NIRI_SOCKET:-}" ] && command -v niri >/dev/null 2>&1; then
            scale=$(niri msg -j outputs 2>/dev/null | jq -r '
              [ .[]
                | select((.name | startswith("Virtual-")) | not)
                | select(.logical != null)
                | .logical.scale
              ] | max // 1' 2>/dev/null || echo 1)
          fi
          export QT_SCALE_FACTOR="''${scale:-1}"

          # The prompt dialog positions itself from QCursor.pos(), which Wayland does not
          # report to clients: it resolves to no screen and the resulting AttributeError
          # takes the whole GUI down on the first prompt. XWayland reports a real cursor,
          # so run under xcb (xwayland-satellite provides it, desktop/niri/niri-xwayland.nix).
          export QT_QPA_PLATFORM=xcb

          # The GUI hides itself whenever a system tray exists (service.py,
          # _show_gui_if_tray_not_available) and has no flag to override that, so launching
          # it looks like nothing happened: Noctalia always provides a tray. Opening the
          # window means poking its StatusNotifierItem, which is also how a second launch
          # raises the running instance instead of starting a doomed duplicate.
          # Every step here tolerates its own failure on purpose: with no tray item yet the
          # greps legitimately match nothing, and errexit would otherwise abort the launch.
          tray_item() {
            items=$(busctl --user get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher \
                      org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null || true)
            for svc in $(printf '%s\n' "$items" | grep -oE ':1\.[0-9]+' || true); do
              owner=$(printf '%s\n' "$(busctl --user list --no-pager 2>/dev/null || true)" \
                        | awk -v s="$svc" '$1 == s { print $2; exit }')
              [ -n "$owner" ] || continue
              if tr '\0' ' ' < "/proc/$owner/cmdline" 2>/dev/null | grep -q 'opensnitch-ui'; then
                printf '%s\n' "$svc"
                return 0
              fi
            done
            return 0
          }

          raise() { busctl --user call "$1" /StatusNotifierItem org.kde.StatusNotifierItem Activate ii 0 0 >/dev/null 2>&1; }

          # Three states to land in the same place, a visible window. Activate toggles, so
          # firing it at an already-open window would hide it: focus that case instead.
          if command -v niri >/dev/null 2>&1; then
            wid=$(niri msg -j windows 2>/dev/null \
                    | jq -r 'first(.[] | select(.app_id != null)
                                       | select(.app_id | test("opensnitch"; "i")) | .id) // empty' 2>/dev/null || true)
            if [ -n "$wid" ]; then
              niri msg action focus-window --id "$wid" >/dev/null 2>&1 || true
              exit 0
            fi
          fi

          running=$(tray_item || true)
          if [ -n "$running" ]; then
            raise "$running" || true
            exit 0
          fi

          opensnitch-ui "$@" &
          ui=$!
          tries=0
          while [ "$tries" -lt 150 ]; do
            svc=$(tray_item || true)
            if [ -n "$svc" ] && raise "$svc"; then
              break
            fi
            kill -0 "$ui" 2>/dev/null || break
            sleep 0.2
            tries=$((tries + 1))
          done
          wait "$ui"
        '';
      };
    in
    {
      config = lib.mkIf enabled {
        # Only the wrapper is installed. pkgs.opensnitch-ui deliberately stays out of the
        # profile: it is reachable through the wrapper's runtimeInputs, and installing it
        # would put a bare `opensnitch-ui` on PATH plus a second opensnitch_ui.desktop in
        # the same profile directory, leaving which one the launcher gets to buildEnv
        # collision order. Launching the bare binary is the bug this file exists to stop.
        home.packages = [ opensnitch-gui ];

        # Replaces the package's own entry, whose Exec calls opensnitch-ui directly. Icon
        # by store path because the package is not in the profile to resolve a bare name.
        xdg.desktopEntries.opensnitch_ui = {
          name = "OpenSnitch";
          genericName = "OpenSnitch Firewall";
          comment = "Interactive application firewall";
          exec = "opensnitch-gui";
          icon = "${pkgs.opensnitch-ui}/share/icons/hicolor/48x48/apps/opensnitch-ui.png";
          terminal = false;
          categories = [
            "System"
            "Security"
            "Monitor"
            "Network"
          ];
        };

        # The tray UI + event log. In "prompt" mode it autostarts (Install below); in
        # "log-only" mode the unit is defined but not wanted, so it never runs on its own
        # and `opensnitch-gui` is the way in.
        systemd.user.services.opensnitch-ui = {
          Unit = {
            Description = "OpenSnitch UI (application firewall prompts + event log)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          # Autostart only in prompt mode. Omitting Install in log-only mode leaves the
          # unit available for `systemctl --user start opensnitch-ui` without auto-running.
          Install = lib.mkIf autostart { WantedBy = [ "graphical-session.target" ]; };
          Service = {
            ExecStart = "${opensnitch-gui}/bin/opensnitch-gui";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
