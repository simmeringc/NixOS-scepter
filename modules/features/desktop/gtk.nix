# GTK theming for the niri session. niri pulls in no desktop environment, so GTK apps (Thunar,
# etc.) fall back to an unstyled default with the brown Tango folder icons. Set a Catppuccin
# Mocha GTK theme and a dark icon set so they match the Noctalia shell (also on Catppuccin, see
# my.desktop.niri.colorScheme) and the dark wallpaper. Blue accent matches the Papirus folder
# icons and the selection highlight. Mocha is the darkest flavour, and matches Noctalia's bundled
# Catppuccin dark exactly (Noctalia's own accent leads mauve, so GTK accent differs by choice).
#
# Gated to niri: GNOME and KDE theme their own GTK apps (gnome-dconf.nix / plasma-config.nix),
# so applying this everywhere would fight them. The osConfig read uses an `or` default for the
# standalone Home Manager path (README.md §5.4), same as the other session-gated modules.
{
  flake.modules.homeManager.gtk =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      # Catppuccin Mocha, blue accent, standard size. The override fixes the flavour/accent so
      # the build only ships the one variant we use; the resulting theme dir is named below.
      catppuccinGtk = pkgs.catppuccin-gtk.override {
        accents = [ "blue" ];
        variant = "mocha";
        size = "standard";
      };
    in
    {
      config = lib.mkIf onNiri {
        gtk = {
          enable = true;
          theme = {
            name = "catppuccin-mocha-blue-standard";
            package = catppuccinGtk;
          };
          iconTheme = {
            name = "Papirus-Dark";
            package = pkgs.papirus-icon-theme;
          };
          # Nudge apps that read the hint to their dark variant (Thunar is GTK3).
          gtk3.extraConfig.gtk-application-prefer-dark-theme = true;
          gtk4.extraConfig.gtk-application-prefer-dark-theme = true;
        };
      };
    };
}
