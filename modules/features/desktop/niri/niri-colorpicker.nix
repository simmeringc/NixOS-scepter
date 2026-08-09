# Screen color picker for the niri session (a ColorSlurp equivalent), bound to Caps+6 in
# config.kdl beside the capture keys (Caps 1-5, niri-screencapture.nix).
#
# hyprpicker is the eyedropper: a magnified loupe over the live screen, click a pixel to pick.
# It talks the wlr protocols directly (layer-shell + screencopy), which niri implements, so it
# works with no portal involvement. Portal-based pickers (the xdg PickColor call) are avoided:
# niri's portal setup does not implement that method.
#
# The bind calls a wrapper instead of hyprpicker -a because -a copies without printing, leaving
# nothing to show the user. The wrapper captures the hex value on stdout, copies it itself, and
# raises a notification with the picked color, which is the ColorSlurp feedback loop. A
# cancelled pick (Escape) exits quietly.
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
          # Also on PATH for direct/manual use (other formats: hyprpicker -f rgb|hsl|cmyk).
          pkgs.hyprpicker
        ];
      };
    };
}
