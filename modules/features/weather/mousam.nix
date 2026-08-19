# Mousam: GTK4/libadwaita weather app. Hourly, tomorrow and 7-day forecasts, air quality, UV,
# pressure, sun and moon position - the detail the bar's weather card has no room for.
#
# Its own genre folder rather than a home in an existing one. `desktop/` is the shell layer
# (fonts, gtk, qt, mime, the per-DE sessions), not an app bucket; `monitoring/` is system
# telemetry, not the sky. The catch-all `apps/` folder is retired, and an app that fits no
# existing genre gets a new one, so this is `notes/obsidian.nix`'s shape: one app, one folder.
#
# Open-Meteo, no API key - the same forecast service Noctalia already queries
# (desktop/niri/noctalia-location.nix). That is why this app and not a better-maintained one:
# gnome-weather reads Met.no, and two models over one coordinate disagree by a degree or two
# constantly, so the app and the bar would contradict each other all day.
#
# The city and the unit system come from my.desktop.location (desktop/location.nix), the same
# option the bar's weather reads, so the two cannot drift apart. Mousam keeps them in dconf, so
# they are declared as dconf settings and reasserted at every activation: a change made in the
# app's own settings panel is reverted on the next switch. Set them in the host.
#
# Declaring the city is also what stops the app searching for one. Mousam's city picker
# geocodes a typed name over the network; a city already in the list is never looked up, so
# this is the same posture as the Noctalia module, reached a different way.
#
# Only those keys. Window geometry, the gradient background and the refresh interval are state
# the app rewrites as it runs, so they stay its own; this is not a full settings dump.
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
    let
      location = osConfig.my.desktop.location or { };
      city = location.city or "";
      latitude = location.latitude or "";
      longitude = location.longitude or "";
      imperial = (location.units or "metric") == "imperial";

      # The city record Mousam stores, one stringified JSON object per city in a `as` list.
      # Hand-built rather than passed through builtins.toJSON because the coordinates must
      # appear as NUMBERS carrying exactly the digits written in the host: Mousam finds the
      # selected city's time zone by comparing `selected-city` against Python's repr of these
      # parsed numbers (CORE_Helpers.get_timezone_from_selected_city), and a mismatch there
      # falls back to UTC without any error. toJSON would re-format a Nix float and break that
      # match. The name is the label; only the coordinates are matched against.
      #
      # The zone is the system's, read from base/locale.nix rather than duplicated: this app
      # shows the local time at the selected city, which is this machine's own zone whenever
      # the declared city is where the machine is.
      #
      # country and state are present but empty. The app writes them when IT adds a city, and
      # one screen passes `country` straight into a Gtk.Label constructor, so the key has to
      # exist as a string rather than be absent and arrive as None. Empty is also why the
      # whole place name goes in `name`: the display joins the three and drops the blanks, so
      # "Boulder, Colorado" reads correctly without this module parsing a free-text label into
      # fields it cannot reliably split.
      timeZone = osConfig.time.timeZone or "UTC";
      cityRecord = ''{"name": "${city}", "country": "", "state": "", "latitude": ${latitude}, "longitude": ${longitude}, "timezone": "${timeZone}"}'';
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.mousam ];

        # Dropped when the host declares no coordinates, leaving the app's own settings alone.
        dconf.settings = lib.mkIf (latitude != "" && longitude != "") {
          "io/github/amit9838/mousam" = {
            added-cities = [ cityRecord ];
            # The app's own key for "which of the added cities is showing", formatted the way
            # it formats it: "latitude,longitude".
            selected-city = "${latitude},${longitude}";
            # metric(km, degC) or imperial(mile, degF), the app's own vocabulary.
            unit = if imperial then "imperial" else "metric";
            # Precipitation is a separate switch and does not follow `unit`, so imperial would
            # otherwise report inches of nothing and millimetres of rain.
            use-inch-for-prec = imperial;
          };
        };
      };
    };
}
