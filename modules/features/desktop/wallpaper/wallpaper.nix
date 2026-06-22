# Desktop wallpaper: the background image, declared desktop-neutrally so any desktop module
# can consume it. The image (wallpaper.jpeg) is bundled in this folder and committed to the
# repo, so it lands in the store closure and reproduces on every host with no manual "set
# background" step. A host overrides my.desktop.wallpaper to point at a different image.
#
# Applying it is per-desktop: GNOME reads this option in desktop/gnome/gnome-background.nix
# and writes the org/gnome/desktop/background dconf keys. A future KDE host would consume the
# same option via plasma-manager.
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.wallpaper = lib.mkOption {
        type = lib.types.path;
        default = ./wallpaper.jpeg;
        description = "Background image for the desktop session. The bundled default lives beside this module; set per host to override.";
      };
    };
}
