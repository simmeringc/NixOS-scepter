# Keep Noctalia's session menu honest: an action this machine cannot perform is not
# offered anywhere. Stock, the hibernate button runs `systemctl hibernate || loginctl
# hibernate` detached (CompositorService.qml), so on this host it finished its 10-second
# countdown and then did nothing at all, with no error anywhere the user could see.
#
# A greyed, struck-through, inert button was built first and REJECTED in use: three passes
# at making a dead control look dead (0.38 opacity, then a struck label on the live surface
# tone, then the vacant slate) all still read as pressable, because a full-size card in a
# row of cards reads as a card whatever colour it is. Removing it is the answer that
# actually works. Do not rebuild the greyed state without a good reason; the argument for
# it, that seeing the full set of session actions is informative, lost to the fact that the
# thing you cannot do is not information you need every time you reach for the power menu.
#
# Availability is DERIVED from the system, not pinned off, so a host that grows the ability
# gets a live button back with no edit here. Two independent things break hibernation and
# either one is fatal:
#
#   nohibernate on the cmdline - set by security.protectKernelImage (security/hardening.nix),
#     because a hibernation image is a way to replace the running kernel.
#   randomEncryption on a swap device (base/swapfile.nix) - a fresh key every boot, so an
#     image written under one boot's key is unreadable by the next.
#
# The kernel param is tested rather than the option that sets it, so a param arriving from
# anywhere else counts too.
#
# TWO HALVES:
#
#  1. This Home Manager module marks the hibernate entry in settings.json `unavailable` and
#     turns `enabled` off. `enabled` off is all it takes to clear the action out of the two
#     places that run it, because both already filter on it: the session menu
#     (SessionMenu.qml) and the app launcher's session search
#     (Launcher/Providers/SessionProvider.qml) read the same powerOptions list. The lock
#     screen's separate hibernate button is pinned off through its own existing switch.
#     Those three need NO patch at all - stock Noctalia does the right thing once the
#     setting says so.
#
#  2. session-menu-unavailable.patch covers the one thing settings cannot: the two places
#     that would offer hibernate BACK. The "Show hibernate" toggle in Settings > Lock
#     Screen (Tabs/LockScreen/BehaviorSubTab.qml) and the hibernate row in Settings >
#     Session Menu (Tabs/SessionMenu/SessionMenuTab.qml) both disappear when the action is
#     marked unavailable. That is what `unavailable` exists for and its only reader: a
#     flag saying "this is not a preference, the machine cannot do it".
#
# The Session Menu editor needs one extra thing: it rebuilds powerOptions wholesale from
# its own list on every save, so an entry it does not show would be DELETED the moment you
# touched anything in that tab, taking the flag with it. The patch re-inserts unavailable
# entries at the index they held, after the visible ones have been renumbered.
#
# Keybinds are renumbered over the entries that stay live, because Noctalia draws them as
# badges (sessionMenu.showKeybinds) and dropping the third of seven would otherwise leave a
# visible gap at 3. Only `enabled`, `unavailable` and `keybind` are touched: order,
# per-entry commands and countdown flags stay app-managed, so rearranging the menu in the
# UI keeps working.
#
# Same jq MERGE shape and login oneshot as the other Noctalia syncs (noctalia-idle.nix,
# noctalia-clock.nix); same overlay-with-patch shape as noctalia-lock-clock/ and
# noctalia-lane-rename/. Written against noctalia-shell 4.7.7; a nixpkgs bump that moves
# these files fails the build loudly, which is what the Security Manager pipeline exists to catch
# before a switch. Rollback: drop the host flip for the patch half and rebuild. Both the
# .nix and the .patch must be git-added or the flake cannot see them.
#
# Gated on the niri desktop; osConfig reads use `or` defaults for the standalone Home
# Manager path.
{
  # Half 2: the shell patch, behind its own flip so it can be rolled back independently.
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.sessionMenuUnavailable.enable =
        lib.mkEnableOption "hide the settings that would re-offer a session action this machine cannot perform (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.sessionMenuUnavailable.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./session-menu-unavailable.patch ];
            });
          })
        ];
      };
    };

  # Half 1: the settings that mark which actions are unavailable.
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      noHibernateParam = builtins.elem "nohibernate" (osConfig.boot.kernelParams or [ ]);
      randomKeySwap = builtins.any (s: s.randomEncryption.enable or false) (osConfig.swapDevices or [ ]);
      hibernateAvailable = !noHibernateParam && !randomKeySwap;

      # Mark hibernate against the derived availability and switch it off with it, then
      # hand out keybinds 1..N over whatever is left on, in the order the menu already has.
      # Entries that are off get an empty keybind, which is how Noctalia's own disabled
      # entry ships. When hibernate is available the flag clears but `enabled` is left
      # alone: turning the action back ON is then a preference, and preferences are the
      # UI's to make, not this file's.
      transformExpr = ''
        .general.showHibernateOnLockScreen = ($hibernate and .general.showHibernateOnLockScreen)
        | .sessionMenu.powerOptions = (
          [ .sessionMenu.powerOptions[]?
            | if .action == "hibernate"
              then (if $hibernate then .unavailable = false else (.unavailable = true | .enabled = false) end)
              else . end ]
          | reduce .[] as $o ({ "n": 0, "out": [] };
              if $o.enabled
              then { "n": (.n + 1), "out": (.out + [$o + { "keybind": ((.n + 1) | tostring) }]) }
              else { "n": .n, "out": (.out + [$o + { "keybind": "" }]) }
              end)
          | .out)
      '';

      # Idempotency asks the transform itself whether it would change anything, so there is
      # one definition of "correct" rather than a per-key check that can drift from it. A
      # value compare, not a byte compare: jq's formatting is not Noctalia's, so comparing
      # the rendered file would rewrite it on every login and churn the shell's watcher.
      checkExpr = ''
        [.sessionMenu.powerOptions, .general.showHibernateOnLockScreen] as $have
        | ${transformExpr}
        | [.sessionMenu.powerOptions, .general.showHibernateOnLockScreen] == $have
      '';

      setNoctaliaSessionMenu = pkgs.writeShellApplication {
        name = "noctalia-set-session-menu";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          hibernate='${if hibernateAvailable then "true" else "false"}'
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              # Both jq programs stay literal single-quoted arguments: assigning one to a
              # shell variable first makes shellcheck read jq's $o as a shell expansion
              # (SC2016) and writeShellApplication fails the build on it.
              if [ "$(jq --argjson hibernate "$hibernate" -r '${checkExpr}' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson hibernate "$hibernate" '${transformExpr}' "$settings" > "$tmp" 2>/dev/null; then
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
        systemd.user.services.noctalia-session-menu = {
          Unit = {
            Description = "Set the Noctalia session menu power options (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaSessionMenu}/bin/noctalia-set-session-menu";
          };
        };
      };
    };
}
