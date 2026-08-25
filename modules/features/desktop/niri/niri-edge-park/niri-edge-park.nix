# Park a column against the edge of the output it is entering or leaving (patches niri).
#
# Departure: niri's ScrollingSpace::move_left/move_right only swap with a neighbouring column,
# so on a lane whose strip is narrower than the output they return false at once and
# MoveColumnLeft/RightOrToMonitorLeft/Right falls through to the next monitor. A lone
# half-width column on DP-2 therefore cannot be moved into the empty half beside it: the window
# jumps to the LG while half of DP-2 stays unreachable, even though opening a second window
# fills that exact spot. The patch gives those two methods a fallback -- slide the view so the
# active column sits flush against that edge of the working area and report true, consuming the
# press. Already parked reports false, which is what still migrates on the following press.
#
# Arrival: move_column_to_output_at() then parks the column it just handed over, against the
# edge it came in through (first slot -> left, last slot -> right). Without it the column takes
# whatever alignment the target view already had, so one arriving at the last slot of a short
# strip jumps the full width of the output it just entered -- the same teleport
# directional-monitor-slot-in.patch fixes on the ordering axis, on the view axis.
#
# The arriving column is measured by Column::expected_width(), added here beside niri's width().
# width() reads the cached tile sizes, which are the sizes the windows last COMMITTED, and a
# column handed to an output of a different width has been asked for the new width but has not
# been given it yet. Right-aligning the old width leaves the column short of the edge by the
# difference -- moving from the LG to DP-2 that is 1256px worth of column dropped into an
# 840px slot, which lands the window near the middle of DP-2 and reads as centered. Left
# alignment is width-independent, so only the leftward move ever showed it.
#
# Parking is view state, not layout state: the column keeps its index, so anything that refits
# the view (opening a window on that lane, for one) undoes it. Centering modes, fullscreen
# and maximized columns, and columns at least as wide as the view are skipped -- they have no
# leftover space, or they position the column themselves. On a strip of several columns that is
# still narrower than the view, parking the end column scrolls the whole strip, because in a
# scrolling layout the view is the thing that moves.
#
# view_padding() is shared with compute_new_view_offset() rather than copied, so a parked column
# keeps landing on the same x a second column would get if upstream changes that rule.
#
# MUST apply after directional-monitor-slot-in.patch: the arrival hunk patches
# move_column_to_output_at(), which that patch introduces. Order comes from overlay merge order
# and a wrong order fails the build at patchPhase rather than silently.
#
# Same packaging as niri-monitor-slot-in/ and srgb-clamp/: overlay appends to niri's patch list,
# all compose. On a niri bump, rebase alongside the others; drop it if upstream grows edge
# parking.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        nixpkgs.overlays = [
          (_final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./column-edge-park.patch ];
            });
          })
        ];
      };
    };
}
