# GTK theming for the niri session. niri pulls in no desktop environment, so GTK apps (Thunar,
# etc.) fall back to an unstyled default with the brown Tango folder icons. Set a clean dark GTK
# theme and icon set so they look consistent with the dark wallpaper and Noctalia shell.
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
    in
    {
      config = lib.mkIf onNiri {
        gtk = {
          enable = true;
          theme = {
            name = "Adwaita-dark";
            package = pkgs.gnome-themes-extra; # ships the Adwaita-dark GTK theme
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
