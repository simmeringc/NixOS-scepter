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

          # Ghostty config keys. Font is the Nerd Font installed in desktop/fonts.nix so
          # prompt and eza glyphs render; the family name is exactly as fontconfig reports
          # it. MesloLGS is Powerlevel10k's recommended font (dev/zsh.nix); size 12 matches
          # the old iTerm profile.
          settings = {
            font-family = "MesloLGS Nerd Font";
            font-size = 12;

            # Afterglow (customized): the exact palette from the macOS iTerm "Afterglow-
            # custom" profile, with brighter greens (2/10) and a tweaked blue (4/12) versus
            # stock Afterglow. Inlined rather than referencing a theme file, matching the
            # tmux module's approach. The #212121 background sits under the green image.
            background = "#212121";
            foreground = "#d0d0d0";
            cursor-color = "#d0d0d0";
            cursor-text = "#151515";
            selection-background = "#303030";
            selection-foreground = "#d0d0d0";
            palette = [
              "0=#151515"
              "1=#ac4142"
              "2=#b9d069"
              "3=#e5b567"
              "4=#5188ad"
              "5=#9f4e85"
              "6=#7dd6cf"
              "7=#d0d0d0"
              "8=#505050"
              "9=#ac4142"
              "10=#b8cf68"
              "11=#e5b567"
              "12=#5087ac"
              "13=#9f4e85"
              "14=#7dd6cf"
              "15=#f5f5f5"
            ];

            # Amber CRT-glow background image. The available images live in
            # shell_background/ (amber and green, several brightness bakes); swap the
            # filename below to switch. The relative path copies the chosen one into the
            # store. `cover` scales it to fill the window; background-opacity makes the whole
            # terminal lightly translucent over the desktop (window blur is unavailable on
            # GNOME Wayland, so the desktop shows through unblurred). 1.0 is fully opaque.
            background-image = "${./shell_background/amber_terminal-100.png}";
            background-image-fit = "cover";
            background-image-position = "center";
            background-opacity = 0.9;
          };
        };
      };
    };
}
