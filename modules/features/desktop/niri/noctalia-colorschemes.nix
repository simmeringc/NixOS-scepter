# Custom Noctalia colour schemes, shipped declaratively. Noctalia scans two scheme directories:
# its read-only bundled set (in the package) and a user "downloaded" dir at
# ~/.config/noctalia/colorschemes/<Name>/<Name>.json (ColorSchemeService.qml). Dropping files
# there by hand is app-managed mutable state, the opposite of the rest of this config, so instead
# Home Manager writes them (out of the store, via xdg.configFile) and they reproduce on every
# machine and survive a wipe. A scheme placed here shows up in Noctalia's picker and is settable
# over IPC by name (the same path niri-session.nix's concern-6 sync uses).
#
# Catppuccin-Blue: Noctalia's bundled Catppuccin is Mocha (dark) with a mauve primary accent and
# is not accent-configurable. To match the GTK/Thunar theme (Catppuccin Mocha, blue accent, see
# desktop/gtk.nix) we take Noctalia's OWN Catppuccin JSON at eval time and override only the
# primary accent to Catppuccin blue, leaving every other colour identical. Reading the bundled
# file (rather than hardcoding the whole palette) means this tracks any upstream tweak to the base
# scheme on the next rebuild; we only ever diverge on the one colour we mean to.
#
# Gunmetal: a self-contained dark palette (not derived from a bundled scheme) built around three
# roles the bar reads directly. mSurface is gunmetal (the transparent bar/panel background; the
# transparency is the bar's own backgroundOpacity, an app-managed setting, not a palette value).
# mPrimary is a muted imperial red and mSecondary is white, which is what makes the workspace
# pills land where we want them: the Workspace widget resolves its focused pill to `primary` and
# its occupied/empty pills to `secondary` (WorkspacePill.qml -> Color.resolveColorKey), so the
# ACTIVE workspace is imperial red and INACTIVE workspaces are white with no per-widget edits.
# The trade-off: mPrimary is the shell-wide accent, so making it imperial red also tints other
# primary-tinted bits (indicators, unread badges, launcher highlight). That is the coherent
# reading of an imperial-red-accented theme; scope it to only the pill by pointing the widget at
# a different role if ever wanted.
#
# Gated to niri like the other Noctalia pieces; merges into flake.modules.homeManager.niri.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      base = builtins.fromJSON (
        builtins.readFile "${pkgs.noctalia-shell}/share/noctalia-shell/Assets/ColorScheme/Catppuccin/Catppuccin.json"
      );
      # Catppuccin blue: Mocha #89b4fa for dark, Latte #1e66f5 for light. Only mPrimary changes;
      # mOnPrimary already reads correctly on blue (dark glyphs on the light-blue accent).
      catppuccinBlue = base // {
        dark = base.dark // {
          mPrimary = "#89b4fa";
        };
        light = base.light // {
          mPrimary = "#1e66f5";
        };
      };

      # Gunmetal: transparent gunmetal surface, muted imperial-red primary (active workspace),
      # white secondary (inactive workspaces). See the header for how the bar reads these.
      gunmetal = {
        dark = {
          mPrimary = "#be3742"; # muted imperial red: active workspace + shell accent
          mOnPrimary = "#ffffff"; # white glyphs on the imperial-red pill
          mSecondary = "#ffffff"; # white: inactive (occupied/empty) workspaces
          mOnSecondary = "#1b2327"; # dark gunmetal glyphs on the white pill
          mTertiary = "#8aa0ab"; # muted steel accent
          mOnTertiary = "#12181b";
          mError = "#ff4d5e"; # a brighter red for criticals, distinct from the accent
          mOnError = "#ffffff";
          mSurface = "#2a3439"; # gunmetal: bar/panel background (transparency is the bar's opacity)
          mOnSurface = "#e6eaec"; # near-white foreground text
          mSurfaceVariant = "#37444b"; # lighter gunmetal for cards/variants
          mOnSurfaceVariant = "#b6c1c6";
          mOutline = "#4a5a62";
          mShadow = "#0d1113";
          mHover = "#9fb4bd"; # steel hover (workspace pill hover)
          mOnHover = "#12181b";
          terminal = {
            normal = {
              black = "#2a3439";
              red = "#ed2939";
              green = "#8fbf7f";
              yellow = "#e0c17a";
              blue = "#6f97ab";
              magenta = "#b08cba";
              cyan = "#7fb5b5";
              white = "#c7cfd3";
            };
            bright = {
              black = "#4a5a62";
              red = "#ff5c6c";
              green = "#a6d29a";
              yellow = "#e7d39a";
              blue = "#8fb2c4";
              magenta = "#c6a6cf";
              cyan = "#9fcaca";
              white = "#e6eaec";
            };
            foreground = "#e6eaec";
            background = "#2a3439";
            selectionFg = "#e6eaec";
            selectionBg = "#4a5a62";
            cursorText = "#2a3439";
            cursor = "#be3742";
          };
        };
        # Noctalia runs dark here; a sensible light variant for completeness. On a light surface
        # "white inactive" is invisible, so the light secondary is gunmetal instead.
        light = {
          mPrimary = "#a83240";
          mOnPrimary = "#ffffff";
          mSecondary = "#2a3439";
          mOnSecondary = "#ffffff";
          mTertiary = "#4a6570";
          mOnTertiary = "#ffffff";
          mError = "#c1121f";
          mOnError = "#ffffff";
          mSurface = "#e7ebed";
          mOnSurface = "#1b2327";
          mSurfaceVariant = "#d2d9dd";
          mOnSurfaceVariant = "#4a5a62";
          mOutline = "#9fadb4";
          mShadow = "#c8ced1";
          mHover = "#4a6570";
          mOnHover = "#ffffff";
          terminal = {
            normal = {
              black = "#e7ebed";
              red = "#c1121f";
              green = "#4f7a3f";
              yellow = "#8a6d1f";
              blue = "#3f6070";
              magenta = "#6f4f7a";
              cyan = "#3f6f6f";
              white = "#4a5a62";
            };
            bright = {
              black = "#d2d9dd";
              red = "#e02a38";
              green = "#5f8a4f";
              yellow = "#9a7d2f";
              blue = "#4f7080";
              magenta = "#7f5f8a";
              cyan = "#4f7f7f";
              white = "#2a3439";
            };
            foreground = "#1b2327";
            background = "#e7ebed";
            selectionFg = "#1b2327";
            selectionBg = "#9fadb4";
            cursorText = "#e7ebed";
            cursor = "#a83240";
          };
        };
      };
    in
    {
      config = lib.mkIf onNiri {
        xdg.configFile."noctalia/colorschemes/Catppuccin-Blue/Catppuccin-Blue.json".text =
          builtins.toJSON catppuccinBlue;
        xdg.configFile."noctalia/colorschemes/Gunmetal/Gunmetal.json".text =
          builtins.toJSON gunmetal;
      };
    };
}
