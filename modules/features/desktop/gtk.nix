# GTK theming for the niri session. niri pulls in no desktop environment, so GTK apps (Ghostty,
# Loupe, the file dialogs, etc.) fall back to an unstyled default with the brown Tango folder
# icons. Set a Catppuccin
# Mocha GTK theme (the darkest flavour) and a dark Papirus icon set as a fixed dark base for
# GTK apps. Deliberately does NOT track my.desktop.niri.colorScheme: the host runs Gunmetal
# there today (Catppuccin-Blue before it), and repainting GTK per scheme would need a packaged
# theme per scheme; a neutral dark-on-dark pairing reads fine under any of them. Blue accent
# matches the Papirus folder icons and the selection highlight.
#
# Gated to niri: GNOME and KDE theme their own GTK apps (gnome-dconf.nix / plasma-config.nix),
# so applying this everywhere would fight them. The osConfig read uses an `or` default for the
# standalone Home Manager path, same as the other session-gated modules.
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
          # Nudge apps that read the hint to their dark variant (GTK3 apps generally).
          gtk3.extraConfig.gtk-application-prefer-dark-theme = true;
          gtk4.extraConfig.gtk-application-prefer-dark-theme = true;
        };
      };
    };
}
