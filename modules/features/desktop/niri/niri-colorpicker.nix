# Screen color picker for the niri session (a ColorSlurp equivalent), in two parts that are
# used together as one workflow (README.md §6.2):
#
#   - hyprpicker: the grab. A magnified loupe over the live screen, click a pixel, hex lands on
#     the clipboard (Caps+6 in config.kdl, beside the capture keys of niri-screencapture.nix).
#   - Eyedropper: the app (launch from Mod+Space). Format conversion (hex, RGB, HSL, CMYK,
#     Oklch, ...), pick history, palette generation, color names. The sophisticated half of
#     ColorSlurp that a bare loupe lacks.
#
# Why two tools: Eyedropper's own pick-from-screen button uses the xdg portal PickColor call,
# which niri's portal setup does not implement, so in-app picking fails here. hyprpicker talks
# the wlr protocols directly (layer-shell + screencopy), which niri does implement, and is the
# only way to grab a pixel at all. The workflow is Caps+6 to pick, paste into Eyedropper for
# anything beyond the hex.
#
# The bind calls a wrapper instead of hyprpicker -a because -a copies without printing, leaving
# nothing to show the user. The wrapper captures the hex value on stdout, copies it itself, and
# raises a notification with the picked color, which is the ColorSlurp feedback loop. A
# cancelled pick (Escape) exits quietly.
#
# Gated on the niri desktop (GNOME and KDE ship their own pickers, and their portals make
# Eyedropper self-sufficient anyway); the osConfig read uses an `or` default for the standalone
# Home Manager path (README.md §5.4, §6), matching the other niri session modules.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Caps+6: pick a pixel -> hex to clipboard + notification. hyprpicker prints nothing and
      # exits nonzero on a cancelled pick, so the empty-check doubles as the cancel path.
      colorPick = pkgs.writeShellApplication {
        name = "color-pick";
        runtimeInputs = [
          pkgs.hyprpicker
          pkgs.wl-clipboard
          pkgs.libnotify
        ];
        text = ''
          color=$(hyprpicker -f hex || true)
          [ -n "$color" ] || exit 0
          printf '%s' "$color" | wl-copy
          notify-send "Color picker" "$color copied to clipboard" || true
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [
          colorPick
          pkgs.eyedropper
          # Also on PATH for direct/manual use (other formats: hyprpicker -f rgb|hsl|cmyk).
          pkgs.hyprpicker
        ];
      };
    };
}
