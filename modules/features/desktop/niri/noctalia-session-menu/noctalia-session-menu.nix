# Keep Noctalia's session menu honest: an action this machine cannot perform is drawn
# greyed and refuses to run, rather than sitting there looking live. Stock, the hibernate
# button runs `systemctl hibernate || loginctl hibernate` detached (CompositorService.qml),
# so on this host it finished its 10-second countdown and then did nothing at all, with no
# error anywhere the user could see.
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
# TWO HALVES, and they only work together:
#
#  1. This Home Manager module writes `unavailable` onto the hibernate entry in
#     settings.json, and forces `enabled` back on for it - an entry has to be enabled to be
#     drawn at all, so "visible but dead" is exactly enabled+unavailable. The consequence,
#     accepted: hibernate cannot be hidden from the menu by hand while it is unavailable.
#
#  2. session-menu-unavailable.patch teaches the shell what `unavailable` means, because
#     stock Noctalia has no such concept - it FILTERS on `enabled` and has no disabled
#     state. The patch fills the button with the vacant slate, strikes its label through,
#     gives it a forbidden cursor, drops its hover highlight, skips it in keyboard
#     navigation, and guards startTimer(), which is the single choke point every
#     activation path reaches. Without the patch, half 1 alone would leave a fully live
#     hibernate button.
#
#     Slate, NOT faded, and NOT the live buttons' surface. Two earlier passes were wrong
#     in opposite directions: Material's 0.38 disabled opacity left the entry too faint to
#     read, which loses the point of keeping it on screen at all; keeping mSurface under a
#     struck-through label left it still looking pressable. The fill is
#     Qt.lighter(Color.mOutline, 1.15) - niri-desktops' vacantTone, the exact tone a
#     workspace pill wears when its lane holds no windows - so "nothing here" reads the
#     same in the session menu as it does on the bar. That tone measures 4.7:1 under
#     mOnSurface, which is why the label stays at full-strength mOnSurface rather than
#     dropping to the variant. Keep the two in step if the tone map ever moves.
#
# Everywhere ELSE the action is offered, it is removed rather than struck through, because
# those places are for doing and configuring rather than for seeing what a session can do:
# the app launcher's session search (Launcher/Providers/SessionProvider.qml, same
# powerOptions list), the "Show hibernate" toggle in Settings > Lock Screen
# (Tabs/LockScreen/BehaviorSubTab.qml), and the entry itself in Settings > Session Menu
# (Tabs/SessionMenu/SessionMenuTab.qml). The lock screen's own hibernate button is pinned
# off through its existing switch.
#
# The Session Menu editor needs one extra thing: it rebuilds powerOptions wholesale from
# its own list on every save, so an entry it does not show would be DELETED the moment you
# touched anything in that tab. The patch re-inserts unavailable entries at the index they
# held, after the visible ones have been renumbered.
#
# Keybinds are renumbered over the entries that stay live, because Noctalia draws them as
# badges (sessionMenu.showKeybinds) and skipping the third of seven would leave a visible
# gap at 3. An unavailable entry gets no badge, which is also what makes the number keys
# unable to reach it. Only `enabled`, `unavailable` and `keybind` are touched: order,
# per-entry commands and countdown flags stay app-managed, so rearranging the menu in the
# UI keeps working.
#
# Same jq MERGE shape and login oneshot as the other Noctalia syncs (noctalia-idle.nix,
# noctalia-clock.nix); same overlay-with-patch shape as noctalia-lock-clock/ and
# noctalia-lane-rename/. Written against noctalia-shell 4.7.7; a nixpkgs bump that moves
# these files fails the build loudly, which is what the Airlock pipeline exists to catch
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
        lib.mkEnableOption "greyed, inert session-menu entries for actions this machine cannot perform (patches noctalia-shell)";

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

      # Mark hibernate against the derived availability, then hand out keybinds 1..N over
      # whatever is left live, in the order the menu already has. Entries that are off or
      # unavailable get an empty keybind, which is how Noctalia's own disabled entry ships
      # and is what keeps the number keys from reaching them.
      transformExpr = ''
        .general.showHibernateOnLockScreen = ($hibernate and .general.showHibernateOnLockScreen)
        | .sessionMenu.powerOptions = (
          [ .sessionMenu.powerOptions[]?
            | if .action == "hibernate"
              then (.unavailable = ($hibernate | not) | .enabled = (.enabled or (.unavailable == true)))
              else . end ]
          | reduce .[] as $o ({ "n": 0, "out": [] };
              if ($o.enabled and ($o.unavailable != true))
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
