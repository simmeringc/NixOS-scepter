# Zellij terminal multiplexer (user app), declarative via Home Manager's programs.zellij.
#
# Replaces the former tmux module: same job (persistent panes and sessions that survive
# detach and reboot), chosen for its discoverable on-screen UI (the tab bar plus the live
# keybinding hints in the status bar) over tmux's invisible, memorize-everything model.
# Ghostty (dev/shell/ghostty.nix) stays the terminal emulator; Zellij runs inside it. A
# terminal emulator can draw tabs but cannot detach a running session or carry it to
# another machine, which is the multiplexer's reason to exist.
#
# Zsh integration is left off on purpose (enableZshIntegration unset): auto-starting zellij from
# the shell rc would nest a multiplexer inside every terminal, including panes and shells spawned
# from within zellij, which we do not want. Instead the niri Mod+Return keybind launches ghostty
# with `-e zellij` (see desktop/niri/config.kdl), so exactly the opt-enter terminal opens inside
# zellij while bare `ghostty` and nested shells stay plain. Launch one by hand anywhere with
# `zellij`, and resume a saved session with `zellij attach` or the session manager (Ctrl-o, w).
#
# What carried over from tmux, and what changed:
#   mouse, deep scrollback, copy-on-select to the system clipboard -> mirrored below.
#   session persistence (tmux-resurrect + tmux-continuum) -> Zellij's built-in
#     serialization (session_serialization + serialize_pane_viewport); resume from the
#     session manager instead of an automatic continuum restore.
#   Afterglow status line -> an Afterglow theme. Zellij's status bar is a themed plugin,
#     not a hand-written format string, so the palette drives the whole UI instead.
#   vim-tmux-navigator (C-h/j/k/l shared across nvim splits and panes) -> NOT replicated.
#     Zellij can do it with a plugin (zellij-nav) plus the nvim side; left out of this
#     straight swap to keep the module simple.
#   Keybindings: Zellij's discoverable defaults are kept (that on-screen hint bar is the
#     whole reason for the switch). They bind bare Ctrl combos (Ctrl-p/n/t/s/o) that shadow
#     some readline keys; press Ctrl-g to toggle "locked" mode and hand those keys back to
#     the shell. A shell-friendly keybinding preset can be added later if the collisions bite.
#
# Gated on the cli role (every interactive host wants it); reads it via osConfig.
# See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.zellij =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.zellij = {
          enable = true;
          package = pkgs.zellij;

          # config.kdl, generated from this attrset by Home Manager's toKDL.
          settings = {
            # Use the Afterglow theme defined below.
            theme = "afterglow";

            # Click panes/tabs, drag borders, wheel-scroll history (the old tmux `mouse`).
            # On by default in Zellij; set explicitly so the intent is visible.
            mouse_mode = true;

            # Deep scrollback, matching tmux's historyLimit = 100000. Cheap at modern RAM.
            scroll_buffer_size = 100000;

            # Copy behaves like the rest of the system, mirroring Ghostty's copy-on-select
            # (dev/shell/ghostty.nix): selecting text writes it straight to the system
            # clipboard, so a highlight then Ctrl+V pastes it anywhere.
            copy_on_select = true;
            copy_clipboard = "system";

            # Titled pane borders, like tmux's pane borders; the active frame picks up the
            # theme accent. niri already frames windows, so flip this to false if the double
            # border feels heavy.
            pane_frames = true;

            # Suppress the rotating "Tip of the day" banner shown in the status bar at
            # startup. The discoverable on-screen hint bar (the reason for the tmux -> zellij
            # switch) stays; only the startup tips are silenced.
            show_startup_tips = false;

            # Session persistence, replacing tmux-resurrect + tmux-continuum: Zellij
            # serializes running sessions to disk, including the visible pane contents
            # (serialize_pane_viewport mirrors resurrect's capture-pane-contents). A crashed
            # or rebooted session is then resurrectable from the session manager (Ctrl-o,
            # then w) or `zellij attach <name>`.
            session_serialization = true;
            serialize_pane_viewport = true;

            # Alt+<number> jumps straight to that tab (Alt 1 -> tab 1 ... Alt 9 -> tab 9),
            # added on top of Zellij's defaults rather than replacing them: no
            # clear-defaults, so Alt h / Alt l still cycle prev/next and every other default
            # binding (and the on-screen hint bar) is untouched. Bound in
            # `shared_except "locked"` so a jump works from any mode except locked (Ctrl-g
            # hands keys back to the shell), which is exactly where the default Alt h/l tab
            # bindings live. Expressed in Home Manager's toKDL node form: `_args` is the
            # bind's key, and the sibling `GoToTab` is the child action node, so each entry
            # renders as `bind "Alt N" { GoToTab N; }`.
            keybinds._children = [
              {
                shared_except = {
                  _args = [ "locked" ];
                  _children = map (n: {
                    bind = {
                      _args = [ "Alt ${toString n}" ];
                      GoToTab = [ n ];
                    };
                  }) (lib.range 1 9);
                };
              }
            ];

            # Afterglow theme, simple color-list format (still supported in 0.44): Zellij
            # derives its whole UI (tab bar, status bar, frames) from these base colors, so
            # one palette themes everything, the way the hand-written tmux status line
            # inlined the same colors. These are the original Afterglow values, matching what
            # dev/shell/tmux.nix used. They are NOT Ghostty's sRGB-clamped palette: that
            # clamp is scoped to Ghostty's own ANSI palette, while Zellij emits truecolor
            # that Ghostty passes through unclamped, so on the wide-gamut panel these read a
            # touch more saturated. Swap in the clamped hexes from ghostty.nix for the
            # panel-accurate look.
            themes.afterglow = {
              fg = "#d0d0d0";
              bg = "#212121";
              black = "#151515";
              red = "#ac4142";
              green = "#b9d069";
              yellow = "#e5b567";
              blue = "#5188ad";
              magenta = "#9f4e85";
              cyan = "#7dd6cf";
              white = "#f5f5f5";
              orange = "#e5b567";
            };
          };
        };
      };
    };
}
