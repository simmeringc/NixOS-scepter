# Directional slot-in for cross-monitor column moves (patches niri).
#
# Upstream 26.04 inserts a column arriving from another monitor to the RIGHT of the
# target's focused column (scrolling.rs add_column: active_column_idx + 1), with no
# notion of which direction it came from. On the three-output desk row (TV / Mac
# stream / LG, 2026-08-20) that reads as teleporting: a column moved right lands in the
# middle of the next screen instead of at its left edge.
#
# The patch threads an explicit column index through the cross-output move
# (move_column_to_output_at -> add_column_at_by_idx -> Monitor/Workspace::add_column_at
# -> ScrollingSpace::add_column, whose idx is clamped so usize::MAX means append):
#
#   moving RIGHT -> the column enters the next monitor at its FIRST slot, pushing the
#   existing columns right; moving LEFT -> LAST slot, pushing nothing. The window lands
#   where it visually arrives.
#
# Applies to MoveColumnLeft/RightOrToMonitorLeft/Right (Mod+Shift+Left/Right in
# config.kdl) and the explicit MoveColumnToMonitorLeft/Right. Up/down and
# workspace-index moves keep upstream behavior: they have no horizontal direction.
# Existing entry points delegate with idx None, so nothing else changes.
#
# Same packaging as niri-ipc-geometry/ and srgb-clamp/: overlay appends to niri's patch
# list, all compose (verified together against the 26.04 source). On a niri bump,
# rebase alongside the others; drop it if upstream grows directional insertion.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        nixpkgs.overlays = [
          (_final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./directional-monitor-slot-in.patch ];
            });
          })
        ];
      };
    };
}
