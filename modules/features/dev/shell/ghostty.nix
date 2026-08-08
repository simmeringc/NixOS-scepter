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
            # Font: pin Ghostty's built-in default family explicitly. Ghostty embeds
            # "JetBrainsMono Nerd Font" and falls back to it when font-family is unset; naming
            # it here makes the choice reproducible and visible rather than implicit. Being a
            # Nerd Font, Powerlevel10k (dev/zsh.nix) and eza glyphs render directly. To switch
            # to the MesloLGS Nerd Font (installed in desktop/fonts.nix, P10k's recommended
            # font), swap the family below.
            font-family = "JetBrainsMono Nerd Font";
            # font-family = "MesloLGS Nerd Font";

            # 1.5 points below Ghostty's built-in default of 12; the comfortable starting
            # size on this display. Ghostty accepts fractional sizes. Ctrl+- / Ctrl+= still
            # adjust size live per window; this only sets the default.
            font-size = 10.5;

            # Every new window/tab starts at font-size above, instead of inheriting the size
            # of the currently focused window. Ghostty defaults this to true, so a new shell
            # would adopt whatever size the last window happened to be zoomed to; we want a
            # new shell to always open at 11. Ctrl+- / Ctrl+= still resize the live window,
            # the change just does not leak into the next one.
            window-inherit-font-size = false;

            # Afterglow (customized): the exact palette from the macOS iTerm "Afterglow-
            # custom" profile, with brighter greens (2/10) and a tweaked blue (4/12) versus
            # stock Afterglow. Inlined rather than referencing a theme file, matching the
            # zellij module's approach. The #212121 background sits under the green image.
            #
            # Note: an sRGB gamut-clamp experiment previously baked a compression matrix into
            # this palette for the host's wide-gamut LG panel. It was reverted to stock
            # Afterglow when the desktop-wide niri clamp was parked. See
            # docs/srgb-color-management-results_07-05-26.md to resume.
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

            # Clipboard: macOS-style, so Super (Cmd) copy/paste works here exactly as it does in
            # every GUI app. Super+C copies the selection; Super+V and Super+Shift+V paste. This
            # matches the system-wide xremap Super->Ctrl remap (desktop/mac-keys.nix), which
            # deliberately EXEMPTS ghostty (app-id com.mitchellh.ghostty) so these native binds
            # handle the terminal instead of a blind Super->Ctrl (which would turn Super+C into
            # SIGINT). Ctrl+C is left untouched = SIGINT (the Unix convention); the stock
            # Ctrl+Shift+C / Ctrl+Shift+V still copy/paste too.
            #
            # Paste moved from Ctrl+V (the old custom bind) to Super+V, which hands Ctrl+V back to
            # readline's quoted-insert and vim's visual-block / literal-insert inside the terminal.
            #
            # Claude Code image paste rides along for free: Super+V runs the same
            # paste_from_clipboard action the old Ctrl+Shift+V did, which is what pastes a clipboard
            # image into Claude. (If it ever regresses, the lever is ~/.claude/keybindings.json ->
            # "super+v": "chat:imagePaste"; ghostty speaks the Kitty keyboard protocol, so Claude
            # can see a real Super+V.)
            # Shift+Insert: the paste keystroke voxtype's dictation sends (ai/voxtype/
            # config.toml paste_keys). GUI toolkits honor it natively but Ghostty does not
            # bind it by default, so without this line dictating into the terminal
            # produced nothing.
            keybind = [
              "super+c=copy_to_clipboard"
              "super+v=paste_from_clipboard"
              "super+shift+v=paste_from_clipboard"
              "shift+insert=paste_from_clipboard"
            ];

            # Highlighting text copies it straight to the SYSTEM clipboard, so a highlight then
            # Super+V (or Ctrl+Shift+V) pastes it. Must be `clipboard`, not `true`: on Linux
            # `true` copies only to the primary selection (middle-click), which Super+V does not
            # read, so highlight-then-Super+V would silently paste nothing. `clipboard` writes
            # both. Trade-off: selecting text to read/scroll overwrites the clipboard; flip to
            # false if that becomes annoying (copy then stays Ctrl+Shift+C only).
            copy-on-select = "clipboard";
          };
        };
      };
    };
}
