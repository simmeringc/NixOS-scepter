# Where this machine is, once, for everything that needs to know. Declared here rather than
# inside a desktop so it is desktop-neutral, the same shape as my.desktop.wallpaper: the value
# belongs to the host, and each consumer reads it.
#
# Consumers:
#   - desktop/niri/noctalia-location.nix  Noctalia's weather card, its forecast coordinates,
#                                         and its temperature unit
#   - weather/mousam.nix                  the Mousam weather app's city list and unit system
#
# THE COORDINATES ARE DECLARED, NOT LOOKED UP. Both consumers otherwise resolve a city name
# over the network, and one of them can derive a location from the source IP. Neither happens
# here: the coordinates are written straight into each app's own store, so nothing is ever
# asked where this machine is. See noctalia-location.nix for the mechanism and the ordering
# rules it needs.
#
# The time zone is NOT here. It is `time.timeZone` in base/locale.nix, which is canonical for
# the whole system and is what every clock already reads; consumers that need a zone string
# read it from there. Two copies of a time zone is one copy too many.
#
# Changing any of this is what the noctalia-location-set skill exists to drive
# (ai/claude/skills/noctalia-location-set/): the apply order is not obvious and a live write
# to the wrong file re-introduces a network lookup.
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.location = {
        city = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "Boulder, Colorado";
          description = "Human-readable place name. A label only: the coordinates below do the work. Empty leaves each consumer's own location untouched.";
        };

        # Strings rather than floats: this is what both apps store, and a Nix float would
        # arrive with its own formatting. Write them the short way, with no trailing zero.
        # Mousam matches its selected city against Python's repr of the parsed number, so
        # "-105.271" matches and "-105.2710" silently does not (mousam.nix).
        latitude = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "40.015";
          description = "Latitude in decimal degrees, negative for south. City-center precision is right: the forecast service snaps to its own grid, so more decimals only sharpen what each request discloses.";
        };

        longitude = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "-105.271";
          description = "Longitude in decimal degrees, negative for west.";
        };

        units = lib.mkOption {
          type = lib.types.enum [
            "metric"
            "imperial"
          ];
          default = "metric";
          description = "Measurement system for weather: imperial is degrees Fahrenheit, miles and inches, metric is Celsius, kilometres and millimetres. Applied to every weather surface, so they cannot disagree.";
        };
      };
    };
}
