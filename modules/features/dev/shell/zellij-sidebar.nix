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
# The layout uses a default_tab_template so the sidebar (and the stock bottom status-bar it
# keeps: mode + the discoverable keybind hints) render on EVERY tab, not just the first. Only the
# top tab-bar is dropped, replaced by the left sidebar. Themed to the Afterglow palette in
# zellij.nix.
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
          // cmux-style Zellij layout: a vertical tab sidebar on the left, your panes in the
          // middle, the stock status-bar (mode + keybind hints) at the bottom. default_tab_template
          // wraps every tab, so the sidebar and status-bar appear on all tabs (`children` is where
          // each tab's own panes go).
          layout {
              default_tab_template {
                  pane split_direction="vertical" {
                      // Left sidebar: one row per tab, Afterglow-matched (see themes.afterglow in
                      // zellij.nix). `size` is the width in columns; `max_name_length`, the colors,
                      // and the indicators are all tunable. Borderless: it is chrome, not a work pane.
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
                      // Your work area (each tab's panes land here).
                      children
                  }
                  // Bottom bar: mode indicator + the discoverable keybind hints (kept from stock).
                  pane size=1 borderless=true {
                      plugin location="zellij:status-bar"
                  }
              }
          }
        '';
      };
    };
}
