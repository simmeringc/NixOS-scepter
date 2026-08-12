# Loupe: the general-purpose image viewer, the still-image counterpart to vlc.nix beside
# this file. Everyday "open this picture" duty, not authoring: raster editing lives in
# production/ (pinta, gimp, krita), vector in inkscape, pixel art in gamedev/aseprite.
# Those editors all claim the image MIME types, so without a viewer installed the desktop
# hands every double-clicked photo to one of them. desktop/mime.nix pins the defaults here.
#
# Chosen over imv/swayimg for format coverage: its glycin decoders read AVIF, HEIF, and
# JPEG XL, which the alternatives leave to GIMP. GTK4, so it scales correctly on the
# fractional-scaled outputs (README.md §6.4).
#
# Package only; there is no programs.loupe HM module and view state is app-managed
# (README.md §6.3). Gated on the graphical role like vlc; reads it via osConfig. See
# modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.loupe =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.loupe ];
      };
    };
}
