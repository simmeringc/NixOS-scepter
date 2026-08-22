# Park a column against the empty edge of its own output before it leaves (patches niri).
#
# niri's ScrollingSpace::move_left/move_right only swap with a neighbouring column, so on a
# workspace whose strip is narrower than the output they return false immediately and
# MoveColumnLeft/RightOrToMonitorLeft/Right falls through to the next monitor. A lone
# half-width column on DP-2 therefore cannot be moved into the empty half beside it: the
# window jumps to the LG while half of DP-2 stays unreachable, even though opening a second
# window fills that exact spot.
#
# The patch gives those two methods a fallback: when there is no column to swap with, slide
# the view so the active column sits flush against that edge of the working area, and report
# true so the press is consumed. It uses compute_new_view_offset()'s own padding rule, so a
# parked column lands on the same x a second column would get. Already parked (within one
# physical pixel) reports false, which is what still sends the column to the next monitor on
# the following press. Centering modes, fullscreen and maximized columns, and columns at
# least as wide as the view are skipped -- they have no leftover space, or position the
# column themselves.
#
# Same packaging as niri-monitor-slot-in/ and srgb-clamp/: overlay appends to niri's patch
# list, all compose. On a niri bump, rebase alongside the others; drop it if upstream grows
# edge parking.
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
