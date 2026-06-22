# Ghostty terminal emulator (user app), declarative via programs.ghostty.
#
# settings is a freeform attrset written to Ghostty's config file; keybindings live
# there too (as `keybind` entries). Scaffolded empty and ready to fill; empty stays a
# near no-op until we add config.
#
# Gated on the graphical role (GUI terminal); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.ghostty =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.ghostty = {
          enable = true;
          package = pkgs.ghostty;

          # Ghostty config keys. Theme is a bundled Catppuccin variant: it supplies the text
          # and ANSI palette colors (the green image covers its background). Font is the Nerd
          # Font installed in desktop/fonts.nix so prompt and eza glyphs render; the family
          # name is exactly as fontconfig reports it. MesloLGS is Powerlevel10k's recommended
          # font (dev/zsh.nix).
          settings = {
            theme = "Catppuccin Mocha";
            font-family = "MesloLGS Nerd Font";
            font-size = 11;

            # Green CRT-glow background image, co-located like desktop/wallpaper and copied
            # into the store by the relative path. `cover` scales it to fill the window;
            # background-opacity makes the whole terminal lightly translucent over the
            # desktop (window blur is unavailable on GNOME Wayland, so the desktop shows
            # through unblurred). Tune opacity to taste; 1.0 is fully opaque.
            background-image = "${./green_terminal.png}";
            background-image-fit = "cover";
            background-image-position = "center";
            background-opacity = 0.9;
          };
        };
      };
    };
}
