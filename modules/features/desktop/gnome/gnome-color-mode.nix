# GNOME sdr-native color mode: gamut-map sRGB content onto a wide-gamut display so it does
# not look oversaturated/neon. Enable per host with my.desktop.gnome.srgbColorMode.enable.
#
# Background: a wide-gamut panel (this host's LG is ~95% DCI-P3) renders sRGB content
# oversaturated unless the compositor maps sRGB into the panel's native gamut. macOS does
# this; GNOME could not until mutter 50 added the "sdr-native" color mode (GNOME 50, 2026).
# It derives the panel primaries/white point/gamma from EDID (no ICC profile involved) and
# does the mapping in the compositor. There is no Settings UI or gsettings key for it yet:
# it is only reachable through `gdctl`, and nothing nix-managed re-asserts it on its own, so
# we apply it at login with a user service. This is the declarative form of the runtime
# `gdctl set ... -c sdr-native` used to test it.
#
# Caveat (why this is an opt-in toggle, not default-on): the feature is brand new and on
# NVIDIA still maturing (mutter 50 / driver 595 here). It may currently be a no-op until
# later mutter/driver updates; it is harmless when it does nothing. See README.md and the
# chat that introduced this.
#
# The service reads the current primary connector and scale from gdctl and re-applies that
# same layout with color-mode sdr-native, so it adds only the color mode and does not
# override the user's resolution/scale. Single-display oriented (this host): it acts on the
# first/primary monitor only.
#
# osConfig reads use `or` defaults so the standalone Home Manager path (README.md §5.4),
# whose stub osConfig carries only my.roles, still evaluates.
{
  # NixOS: host-facing toggle, declared alongside the other desktop options
  # (desktop/options.nix), so it merges into modules.nixos.desktop.
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.gnome.srgbColorMode.enable = lib.mkEnableOption ''
        forcing GNOME's mutter sdr-native color mode at login, to gamut-map sRGB onto a
        wide-gamut display so it is not oversaturated (needs mutter >= 50; still
        experimental on NVIDIA)'';
    };

  # Home Manager: the login service that applies the color mode.
  flake.modules.homeManager.gnome-color-mode =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onGnome = (osConfig.my.desktop.environment or "gnome") == "gnome";
      enabled = osConfig.my.desktop.gnome.srgbColorMode.enable or false;

      # Re-apply the current primary monitor layout with color-mode sdr-native added.
      apply = pkgs.writeShellScript "gnome-apply-sdr-native" ''
        export PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.gnugrep
            pkgs.mutter
          ]
        }
        # Wait for mutter's DisplayConfig to report a monitor: the session may still be
        # starting when this unit runs.
        conn=""
        state=""
        for _ in $(seq 1 30); do
          state=$(gdctl show --verbose 2>/dev/null) || state=""
          conn=$(printf '%s\n' "$state" | grep -oE '(DP|HDMI-A|eDP|DVI-[ID])-[0-9]+' | head -n1)
          [ -n "$conn" ] && break
          sleep 1
        done
        [ -n "$conn" ] || exit 0
        # Only act if this display advertises sdr-native, else gdctl would error.
        printf '%s\n' "$state" | grep -qi 'sdr-native' || exit 0
        # Preserve the current scale so we add only the color mode, not a layout override.
        scale=$(printf '%s\n' "$state" | grep -oE 'Scale: [0-9.]+' | head -n1 | grep -oE '[0-9.]+')
        [ -n "$scale" ] || scale=1
        gdctl set -L -p -s "$scale" -M "$conn" -c sdr-native || true
      '';
    in
    {
      config = lib.mkIf (onGnome && enabled) {
        systemd.user.services.gnome-srgb-color-mode = {
          Unit = {
            Description = "Apply GNOME sdr-native color mode (sRGB gamut-map on wide-gamut display)";
            After = [ "graphical-session.target" ];
            PartOf = [ "graphical-session.target" ];
          };
          Service = {
            Type = "oneshot";
            ExecStart = toString apply;
            RemainAfterExit = true;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };
    };
}
