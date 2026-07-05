# cmux-style vertical tab sidebar for Zellij, added purely on top of dev/shell/zellij.nix.
#
# Recreates cmux's defining feature: a tabbed sidebar down the left, one row per tab, which a
# terminal multiplexer normally lacks. Zellij's stock top bar is the barely-configurable
# `tab-bar` plugin, so a real sidebar needs a third-party plugin placed by a custom layout.
#
# Deliberately a separate, additive file: it merges into the SAME
# flake.modules.homeManager.zellij aspect (deferredModule merge, README §5.1a), so the base
# module's settings and header stay untouched. It only sets keys that zellij.nix never set (a
# new `default_layout` and a layout file under xdg.configFile), so nothing there is overwritten.
#
# Off-the-shelf plugin: cfal/zellij-vertical-tabs v0.1.0 (needs Zellij >= 0.40; we run 0.44.3),
# pinned by hash as a fixed-output derivation, the repo's "pin an external artifact" pattern
# (like Ghostty's bundled images). The layout loads it from that store path.
#
# The layout is a flat pane arrangement (the shape of Zellij's stock default layout and the
# plugin's own example): the sidebar plugin, a bare shell pane, and the stock status-bar it keeps
# (mode + the discoverable keybind hints). That flat form is Zellij's per-tab template, so all
# three appear on every tab. The stock top tab-bar and bottom status-bar are both KEPT; the left
# sidebar is added alongside them (purely additive), so the tab list shows both top and left. Themed
# to the Afterglow palette in zellij.nix. (A default_tab_template with `children` was tried first
# but spawned zero shell panes, so sessions opened empty and glitched; the flat form with an
# explicit bare pane is what Zellij and the plugin's examples actually use. Do not reintroduce it.)
#
# First run: the plugin asks once to grant ReadApplicationState + ChangeApplicationState. Focus
# the sidebar pane and press `y`; the grant is remembered (keyed by the store path, stable until
# this version is bumped). Until granted, the sidebar shows a permission prompt instead of tabs.
#
# Zellij config does not hot-reload into a running session (Home Manager swaps the config symlink
# underneath it), so after a rebuild close existing sessions (`zellij kill-all-sessions`) or open
# a fresh terminal to see the sidebar. Get the old plain UI for one session with
# `zellij --layout default`.
#
# Gated on the cli role like the base module; reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.zellij =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # cfal/zellij-vertical-tabs v0.1.0, the sidebar plugin WASM. Fixed-output: the hash pins
      # the exact release artifact, so the fetch is reproducible and sandbox-friendly. To update,
      # bump the URL tag and the hash together (`nix store prefetch-file <url>` prints the hash).
      verticalTabs = pkgs.fetchurl {
        url = "https://github.com/cfal/zellij-vertical-tabs/releases/download/v0.1.0/zellij-vertical-tabs.wasm";
        hash = "sha256-UxCRtWqzvAAIvRTeGfcZheOrhYURDuAh747kE1ViAqI=";
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.cli {
        # Make the cmux layout the default for every Zellij session. A new top-level settings
        # key, so it merges with (does not overwrite) the block in zellij.nix. Revert per session
        # with `zellij --layout default`.
        programs.zellij.settings.default_layout = "cmux";

        # The layout. programs.zellij has no layouts option, so it lands as a plain config file at
        # ~/.config/zellij/layouts/cmux.kdl, where Zellij resolves layout names. The sidebar plugin
        # is loaded from the pinned store path above.
        xdg.configFile."zellij/layouts/cmux.kdl".text = ''
          // cmux-style Zellij layout, purely additive: the stock top tab-bar and bottom status-bar
          // are both kept, with a vertical tab sidebar added on the left and your shell to its right.
          // Flat pane form, like Zellij's stock default and the plugin's example, so it is the per-tab
          // template AND spawns a shell (the bare `pane`). Do not switch this to
          // default_tab_template/`children`: that spawned zero shell panes here, so sessions opened
          // empty and glitched.
          layout {
              // Top bar: the stock tab-bar, kept (the sidebar is added alongside it, not instead of it).
              pane size=1 borderless=true {
                  plugin location="zellij:tab-bar"
              }
              pane split_direction="vertical" {
                  // Left sidebar: one row per tab, Afterglow-matched (see themes.afterglow in
                  // zellij.nix). `size` is the width in columns; `max_name_length`, the colors, and
                  // the indicators are all tunable. Borderless: it is chrome, not a work pane.
                  pane size=24 borderless=true {
                      plugin location="file:${verticalTabs}" {
                          // Inactive tab: blue index, dim colon, foreground name (truncated to 15).
                          format " #[fg=#5188ad]{index}#[fg=#505050]:#[fg=#d0d0d0]{=15:name}"
                          // Active tab: filled highlight row, green index/indicators, white name.
                          format_active "#[bg=#303030,fill] #[fg=#b9d069]{index}#[fg=#505050]:#[fg=#f5f5f5]{=15:name} #[fg=#b9d069]{indicators}"
                          indicator_active "●"
                          indicator_fullscreen "□"
                          indicator_sync "⇄"
                          max_name_length 15
                          // 1-indexed to match the Alt+1..9 tab jumps in zellij.nix (GoToTab is 1-based).
                          start_index 1
                          border "#[fg=#505050]│"
                          padding_top 0
                      }
                  }
                  // Your shell: a bare terminal pane, focused so keystrokes land here, not the sidebar.
                  pane focus=true
              }
              // Bottom bar: mode indicator + the discoverable keybind hints (kept from stock).
              pane size=1 borderless=true {
                  plugin location="zellij:status-bar"
              }
          }
        '';
      };
    };
}
