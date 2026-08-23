# Keep Noctalia's session menu honest: offer hibernate only on a system that can actually
# hibernate. The button runs `systemctl hibernate || loginctl hibernate` detached
# (CompositorService.qml), so on this host it counts its 10-second countdown down and then
# does nothing at all, with no error anywhere the user can see.
#
# Availability is DERIVED from the system rather than pinned off, so a host that grows the
# ability gets the button back with no edit here. Two independent things break hibernation
# and either one is fatal:
#
#   nohibernate on the cmdline - set by security.protectKernelImage (security/hardening.nix),
#     because a hibernation image is a way to replace the running kernel.
#   randomEncryption on a swap device (base/swapfile.nix) - a fresh key every boot, so an
#     image written under one boot's key is unreadable by the next.
#
# The kernel param is tested rather than the option that sets it, so a param arriving from
# anywhere else counts too.
#
# Noctalia FILTERS disabled entries out (SessionMenu.qml builds its list from
# powerOptions where .enabled), it does not render them greyed. Hiding is therefore the
# only behaviour available without patching the shell, and it is the better one: a button
# that can never work is not information. The same powerOptions list gates the app
# launcher's session search (Launcher/Providers/SessionProvider.qml), so this one setting
# covers both places the action is reachable. The lock screen has its own switch, already
# off (general.showHibernateOnLockScreen).
#
# Keybinds are renumbered over the entries that remain, because Noctalia shows them as
# badges (sessionMenu.showKeybinds) and removing the third of seven would otherwise leave a
# visible gap at 3. Only `enabled` and `keybind` are touched: order, per-entry commands and
# countdown flags stay app-managed, so rearranging the menu in the UI keeps working.
#
# Same jq MERGE shape and login oneshot as the other Noctalia syncs (noctalia-idle.nix,
# noctalia-clock.nix). Gated on the niri desktop; osConfig reads use `or` defaults for the
# standalone Home Manager path.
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

      noHibernateParam = builtins.elem "nohibernate" (osConfig.boot.kernelParams or [ ]);
      randomKeySwap = builtins.any (s: s.randomEncryption.enable or false) (osConfig.swapDevices or [ ]);
      hibernateAvailable = !noHibernateParam && !randomKeySwap;

      # Flip hibernate to the derived availability, then hand out keybinds 1..N over
      # whatever is left enabled, in the order the menu already has them. Entries that are
      # off get an empty keybind, which is how Noctalia's own disabled entry ships.
      transformExpr = ''
        .sessionMenu.powerOptions = (
          [ .sessionMenu.powerOptions[]?
            | if .action == "hibernate" then .enabled = $hibernate else . end ]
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
        .sessionMenu.powerOptions as $have
        | ${transformExpr}
        | .sessionMenu.powerOptions == $have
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
