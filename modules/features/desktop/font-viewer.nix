# GNOME Font Viewer: previews a .ttf/.otf on double-click and can install it to
# ~/.local/share/fonts. Nothing else installed claims the font types, so a downloaded font
# file had no handler at all and the desktop did nothing with it.
#
# Deliberately not folded into fonts.nix beside it: that file declares the system font set
# (nixos class, fonts.packages, what every app can render), while this is a user app for
# inspecting a font file before it is anywhere near the config. Drop either and the other
# still works, which is the test for two concerns rather than one (README.md §6.2).
#
# Sole claimant for the font types, so desktop/mime.nix does not pin it; there is nothing
# to outrank. Gated on the graphical role; reads it via osConfig.
{
  flake.modules.homeManager.font-viewer =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.gnome-font-viewer ];
      };
    };
}
