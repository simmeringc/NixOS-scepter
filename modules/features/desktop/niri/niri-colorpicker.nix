# Screen color picker for the niri session (a ColorSlurp equivalent), in two parts that are
# used together as one workflow (README.md §6.2):
#
#   - hyprpicker: the grab (Caps+6 in config.kdl, via the color-pick wrapper below). A
#     magnified zoom loupe over the live screen, click a pixel, hex lands on the clipboard
#     with a notification.
#   - Eyedropper: the app (launch from Mod+Space). Format conversion (hex, RGB, HSL, CMYK,
#     Oklch, ...), pick history, palette generation, color names.
#
# Why hyprpicker when Eyedropper can pick by itself: niri does serve the portal PickColor
# chain (it implements org.gnome.Shell.Screenshot on the session bus, and the gnome portal
# backend forwards the xdg PickColor call there), and Eyedropper's in-app pick button works.
# But live testing (08-09-26) showed niri's picker is a bare crosshair with no zoom/magnifier,
# and it can only be started from the app's button, not a hotkey. hyprpicker provides the
# loupe and the one-keystroke pick-to-clipboard flow, so both tools are shipped deliberately.
# (History: hyprpicker landed, was removed on the belief the portal path made it redundant,
# and came back once testing showed the portal picker's UX gap.)
#
# The bind calls a wrapper instead of hyprpicker -a because -a copies without printing,
# leaving nothing to show the user. The wrapper captures the hex value on stdout, copies it
# itself, and raises a notification with the picked color, which is the ColorSlurp feedback
# loop. A cancelled pick (Escape) exits quietly.
#
# Gated on the niri desktop (GNOME and KDE ship their own pickers); the osConfig read uses an
# `or` default for the standalone Home Manager path (README.md §5.4, §6), matching the other
# niri session modules.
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
