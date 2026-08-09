# Screen color picker for the niri session (a ColorSlurp equivalent): Eyedropper, launched
# from Caps+6 in config.kdl (beside the capture keys of niri-screencapture.nix) or Mod+Space.
# One app owns the whole loop: pick from screen, format conversion (hex, RGB, HSL, CMYK,
# Oklch, ...), pick history, palette generation, color names.
#
# Its pick-from-screen button works on niri, which is not obvious: Eyedropper calls the xdg
# portal PickColor method, the gnome portal backend (Screenshot interface, see
# niri-portals.conf default=gnome) forwards that to org.gnome.Shell.Screenshot.PickColor, and
# niri itself serves that D-Bus interface, PickColor included (verify:
# busctl --user introspect org.gnome.Shell.Screenshot /org/gnome/Shell/Screenshot). No wlr
# protocol-level picker (hyprpicker) is needed; one shipped here briefly on the wrong belief
# that this chain was missing.
#
# Gated on the niri desktop (GNOME and KDE ship their own pickers); the osConfig read uses an
# `or` default for the standalone Home Manager path (README.md §5.4, §6), matching the other
# niri session modules.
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
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [ pkgs.eyedropper ];
      };
    };
}
