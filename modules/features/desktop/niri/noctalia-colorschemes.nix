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
    in
    {
      config = lib.mkIf onNiri {
        xdg.configFile."noctalia/colorschemes/Catppuccin-Blue/Catppuccin-Blue.json".text =
          builtins.toJSON catppuccinBlue;
      };
    };
}
