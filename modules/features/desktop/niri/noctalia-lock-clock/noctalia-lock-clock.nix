# Lock screen clock: float it left above the password, and print the bar's format.
#
# Stock, the clock sits in a 90x90 slot at the right end of the lock screen's header
# card, drawing Settings.data.general.clockFormat with clockStyle "custom". That format
# defaults to "hh\nmm" — zero-padded 24-hour hours stacked over minutes — which is where
# the "military time" look comes from. It cannot be fixed in settings alone: a 12-hour
# string with seconds does not fit the box it is drawn in, so the box has to move.
#
# The patch takes the clock out of the header card, which keeps identity only (avatar,
# greeting, date), and floats it left in the empty band above the password input,
# printing "ddd MMM dd  h:mm:ss AP" — the same string niri-clock.nix pins on the bar's
# Clock widget, so the desktop and the lock screen spell the time identically. Change the
# format in BOTH places or they drift apart; that duplication is the cost of the bar's
# format living in app-managed settings.json while the lock screen's lives in QML.
#
# Overlay-with-patch, same shape as noctalia-lane-rename/ and srgb-clamp/. Written
# against noctalia-shell 4.7.7; a nixpkgs bump that moves these files fails the build
# loudly, which is exactly the failure mode the Airlock pipeline exists to catch before a
# switch. Rollback: drop the host flip and rebuild for stock noctalia-shell. Both this
# file and the .patch must be git-added or the flake cannot see them (README.md §10).
#
# Note this stacks with the lane-rename overlay: both override the same package, so their
# patch lists concatenate rather than one replacing the other.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.lockClock.enable =
        lib.mkEnableOption "lock screen clock floated left in the bar's time format (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.lockClock.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./lock-screen-clock.patch ];
            });
          })
        ];
      };
    };
}
