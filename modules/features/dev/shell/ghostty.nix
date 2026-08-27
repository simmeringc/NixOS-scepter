# Ghostty terminal emulator (user app), declarative via programs.ghostty.
#
# settings is a freeform attrset written to Ghostty's config file; keybindings live
# there too (as `keybind` entries).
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
            # Nerd Font, Powerlevel10k (dev/shell/zsh.nix) and eza glyphs render directly. To switch
            # to the MesloLGS Nerd Font (installed in desktop/fonts.nix, P10k's recommended
            # font), swap the family below.
            font-family = "JetBrainsMono Nerd Font";
            # font-family = "MesloLGS Nerd Font";

            # 1 point below Ghostty's built-in default of 12; the comfortable starting
            # size on this display. Ghostty accepts fractional sizes. Ctrl+- / Ctrl+= still
            # adjust size live per window; this only sets the default.
            font-size = 11;

            # Every new window/tab starts at font-size above, instead of inheriting the size
            # of the currently focused window. Ghostty defaults this to true, so a new shell
            # would adopt whatever size the last window happened to be zoomed to; we want a
            # new shell to always open at 11. Ctrl+- / Ctrl+= still resize the live window,
            # the change just does not leak into the next one.
            window-inherit-font-size = false;

            # Draw a titlebar on every terminal, so each window says what it is running.
            # Programs own the title: oh-my-zsh writes the cwd when idle and the running
            # command when busy (dev/shell/zsh.nix), and Claude Code overwrites both with
            # its session title prefixed by a state glyph (a spinner while a turn runs).
            # Nothing was showing that: niri sets `prefer-no-csd` (desktop/niri/config.kdl)
            # so `auto` resolved to server-side decorations, and niri draws a focus ring
            # with no text. `client` overrides the compositor preference for ghostty alone
            # and brings back its GTK header. Cost, accepted: a measured 46px off the top of
            # every terminal, about three lines at font-size 11.
            window-decoration = "client";

            # Paint that header with the terminal's own background/foreground (#212121 on
            # #d0d0d0) instead of the GTK theme. Required, not cosmetic: the default `auto`
            # picks the theme from the system preference here, not from the configured
            # background, so the first build came up with a white Adwaita headerbar glued
            # to a near-black terminal. `ghostty` is Linux-only, which is fine - this whole
            # module is gated on the graphical role of a NixOS host.
            window-theme = "ghostty";

            # No "Close Window?" dialog when a window with live sessions is asked to
            # close. The compositor owns close confirmation now: Mod+Q is a deliberate
            # keypress, and the desktop/lane sweeps (Mod+Alt+Q / Hyper+Q) already
            # confirm with a double-press before niri asks each window to close -
            # ghostty's dialog was a second ask stacked on an already-confirmed close,
            # and it blocked the sweep. Trade-off, accepted: nothing asks before
            # closing a terminal with a running job.
            confirm-close-surface = false;

            # Afterglow (customized): the macOS iTerm "Afterglow-custom" palette, with
            # brighter greens (2/10) and a tweaked blue (4/12) versus stock. The #212121
            # background sits under the green image. The desktop-wide sRGB clamp
            # (niri/srgb-clamp/) handles gamut, so these stay stock sRGB values.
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
            # shell-background/ (amber and green); swap the filename below to switch. Amber
            # comes in three bakes and the numbers run BACKWARDS to what they look like:
            # measured mean luminance falls as the number rises, so -110 is the DARKEST, not
            # the brightest (0.0211 / 0.0183 / 0.0158 for -90 / -100 / -110). -100 is in use;
            # the darkest bake, -110, was tried on 2026-08-27 and rejected as too dim, and the
            # green it replaced earlier that day stays as the spare. The relative path copies
            # the chosen one into the store. The measured table and the palette cost are in
            # subsystems/terminal/2026-08-21_terminal-stack.md.
            # `stretch` fills the window with the WHOLE image, not preserving aspect. `cover`
            # was the previous setting and crops: the image is 600x423, squarer than any
            # terminal here, so filling the width overflows the height and the excess is cut.
            # Fullscreen on the LG that showed 80% of the image; in a half-width tile, 63%.
            # `contain` would show all of it but leave 20-37% of the window as flat #212121.
            # Stretch is safe HERE specifically because this image is a soft gradient with no
            # straight lines or text to skew - it would be the wrong choice for artwork.
            # background-image-position is inert under stretch; kept for a switch back.
            #
            # background-opacity makes the whole terminal lightly translucent over the desktop
            # (window blur is unavailable on GNOME Wayland, so the desktop shows through
            # unblurred). 1.0 is fully opaque; 0.8 is the setting in use. It applies to the
            # window background only, not to the cells (background-opacity-cells stays
            # false), so text keeps full contrast at any value here.
            #
            # background-image-opacity is 1, which means the amber image is composited ONTO
            # the background color first and the pair is then faded together. So the image
            # fades with this number rather than masking it: the amber tint and the
            # see-through are one dial, not two, and 0.2 (tried 2026-08-27) left the image
            # only just visible. Raising background-image-opacity above 1 would multiply the
            # image back up - at the cost of making the window that much more solid, since
            # `stretch` means the image covers every pixel.
            #
            # A prerequisite lives in desktop/niri/config.kdl: niri would otherwise draw its
            # focus ring as a solid rectangle BEHIND the window, which any value below 1.0
            # here turns into a wash of the ring color over the amber.
            background-image = "${./shell-background/amber-terminal-100.png}";
            background-image-fit = "stretch";
            background-image-position = "center";
            background-opacity = 0.8;

            # Clipboard: macOS-style, so Super (Cmd) copy/paste works here exactly as it does in
            # every GUI app. Super+C copies the selection; Super+V and Super+Shift+V paste. This
            # matches the system-wide xremap Super->Ctrl remap (input/mac-keys.nix), which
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
            #
            # There is deliberately NO dictation entry here. voxtype's watcher chords are
            # swallowed once, globally, by niri binds (desktop/niri/config.kdl, Alt+Grave
            # and Alt+Shift+Grave); a per-app copy here is rejected.
            # The gap it would cover is a FULLSCREEN terminal, where fullscreen-focus
            # swaps niri onto a cut-down bind set: that set is meant to stay small, and a
            # terminal exception is not worth widening it for.
            keybind = [
              "super+c=copy_to_clipboard"
              "super+v=paste_from_clipboard"
              "super+shift+v=paste_from_clipboard"
              "shift+insert=paste_from_clipboard"

              # Splits on the letters that name them: D splits down, R splits right.
              # Ghostty ships these on ctrl+shift+e and ctrl+shift+o; those are unbound
              # rather than kept as aliases, so one chord means one thing. Ctrl+Shift is
              # safe to take here - niri only grabs Mod (Super) chords, so nothing at the
              # compositor level ever sees these.
              "ctrl+shift+d=new_split:down"
              "ctrl+shift+r=new_split:right"
              "ctrl+shift+e=unbind"
              "ctrl+shift+o=unbind"
              #
              # No chord closes a single split, deliberately. Ctrl+D (or exit) ends the
              # pane's shell and ghostty removes the pane, which is one keystroke and needs
              # no bind. Note that the obvious-looking default, ctrl+shift+w, is
              # close_tab:this and takes every split in the tab with it.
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
