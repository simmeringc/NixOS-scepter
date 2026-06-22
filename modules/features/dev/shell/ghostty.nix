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

          # Ghostty config keys.
          settings = {
            # Font: pin Ghostty's built-in default explicitly. Ghostty embeds "JetBrainsMono
            # Nerd Font" and falls back to it when font-family is unset; naming it here makes
            # the choice reproducible and visible rather than implicit. Being a Nerd Font,
            # Powerlevel10k (dev/zsh.nix) and eza glyphs render directly. To switch to the
            # MesloLGS Nerd Font (installed in desktop/fonts.nix, P10k's recommended font) at
            # size 12 to match the old iTerm profile, swap the family below and uncomment size.
            font-family = "JetBrainsMono Nerd Font";
            # font-family = "MesloLGS Nerd Font";
            # font-size = 12;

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

            # Green CRT-glow background image. The available images live in
            # shell_background/ (green and amber); swap the filename below to switch. The amber
            # bakes (amber_terminal-90.png, -100, -110, increasing brightness) are kept for
            # when we want them. The relative path copies the chosen one into the store.
            # `cover` scales it to fill the window; background-opacity makes the whole terminal
            # lightly translucent over the desktop (window blur is unavailable on GNOME
            # Wayland, so the desktop shows through unblurred). 1.0 is fully opaque.
            background-image = "${./shell_background/green_terminal.png}";
            background-image-fit = "cover";
            background-image-position = "center";
            background-opacity = 1;

            # Clipboard: behave like the rest of the system (GUI apps already do Ctrl+C/V).
            #
            # Ctrl+V pastes. Ctrl+C is deliberately NOT rebound: in a terminal it must stay
            # SIGINT (interrupt the running command), the universal Unix convention. Copy
            # therefore happens two ways instead: copy-on-select below (just highlight), and
            # the stock Ctrl+Shift+C. Caveat: this Ctrl+V shadows readline's quoted-insert and
            # vim's visual-block / literal-insert inside the terminal; accepted to keep paste
            # uniform with every GUI app.
            keybind = [
              "ctrl+v=paste_from_clipboard"
            ];

            # Highlighting text copies it straight to the SYSTEM clipboard, so a highlight then
            # Ctrl+V (or Ctrl+Shift+V) pastes it. Must be `clipboard`, not `true`: on Linux
            # `true` copies only to the primary selection (middle-click), which Ctrl+V does not
            # read, so highlight-then-Ctrl+V would silently paste nothing. `clipboard` writes
            # both. Trade-off: selecting text to read/scroll overwrites the clipboard; flip to
            # false if that becomes annoying (copy then stays Ctrl+Shift+C only).
            copy-on-select = "clipboard";
          };
        };
      };
    };
}
