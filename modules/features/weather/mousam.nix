# Mousam: GTK4/libadwaita weather app. Hourly, tomorrow and 7-day forecasts, air quality, UV,
# pressure, sun and moon position - the detail the bar's weather card has no room for.
#
# Its own genre folder rather than a home in an existing one. `desktop/` is the shell layer
# (fonts, gtk, qt, mime, the per-DE sessions), not an app bucket; `monitoring/` is system
# telemetry, not the sky. README.md §6.2 retired the catch-all `apps/` folder and says to
# create a genre when none fits, so this is `notes/obsidian.nix`'s shape: one app, one folder.
#
# Open-Meteo, no API key - the same forecast service Noctalia already queries
# (desktop/niri/noctalia-location.nix). That is why this app and not a better-maintained one:
# gnome-weather reads Met.no, and two models over one coordinate disagree by a degree or two
# constantly, so the app and the bar would contradict each other all day.
#
# Package only. Its location and units stay app-managed (README.md §6.3): they are typed once
# into a settings panel, and declaring them would drag the coordinates out of the niri
# namespace they currently sit in for a value nothing else reads. The location skill flags it
# as a manual surface instead (ai/claude/skills/noctalia-location-set/SKILL.md, step 5).
#
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.mousam =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.mousam ];
      };
    };
}
