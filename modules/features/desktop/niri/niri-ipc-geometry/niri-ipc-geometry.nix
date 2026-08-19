# Populate tile_pos_in_workspace_view for TILED windows in niri's IPC (patches niri).
#
# Upstream 26.04 fills that field only for floating windows (floating.rs); the scrolling
# layout leaves it None even though every ingredient sits in the same file: view_pos()
# is the scroll offset, column_x() the column position, Column::tiles() yields each
# tile's offset. The patch combines them exactly like floating does -- no animated
# render offsets (upstream's own comment: avoids IPC spam mid-animation), rounded to
# physical pixels.
#
# The consumer is the Hyper+4 window-capture overlay (niri-screencapture.nix,
# shot-window-edit): with real geometry it can hand slurp one box per visible window and
# get the CleanShot-style hover-highlight picker, which niri's bare-crosshair
# pick-window mode cannot offer. The script detects null geometry and falls back to
# pick-window, so stock niri (patch dropped on a bump, standalone HM) degrades to the
# old behavior instead of breaking.
#
# Same packaging as srgb-clamp/: overlay appends to niri's patch list, both compose.
# Unconditional under the niri desktop -- rollback is reverting the commit. On a niri
# bump, rebase this patch alongside the clamp's (README.md §2).
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        nixpkgs.overlays = [
          (_final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./tile-pos-in-workspace-view.patch ];
            });
          })
        ];
      };
    };
}
