# Hide niri's trailing spare workspace until you go there.
#
# niri keeps exactly one empty unnamed workspace at the bottom of every output. It is an
# invariant, not a lane you made: it exists so there is always somewhere for the next
# window to land, and it becomes real the moment something arrives on it. But every
# surface draws it as an ordinary lane, so the overview always ends in a blank workspace
# standing by and the bar always carries a blank pill after the real ones. That reads as
# "you left something over there", every time, for a thing that is never anything.
#
# With this on, new lanes are deliberate: nothing draws the spare until you are standing
# on it, and standing on it is precisely what Hyper+N does (config.kdl binds it to the
# niri-desktops plugin's newLane, which focuses the spare). Make a lane when you want one;
# see exactly the lanes you made the rest of the time.
#
# Three surfaces have to agree or the spare simply reappears in another spelling:
#
#   1. niri's overview, patched here (niri-hide-spare-lane.patch). One filter in
#      Monitor::workspaces_with_render_geo_idx(), the single iterator both rendering and
#      pointer hits read the on-screen workspace set from.
#   2. The bar's workspace pills, patched here (workspace-hide-spare-lane.patch) into
#      noctalia-shell's stock Workspace widget.
#   3. The niri-desktops plugin's overview lane labels, in that plugin's Main.qml (it
#      already computes isSpare for the close button; the label binding now uses it too).
#      Not gated on this option: the plugin is a live symlink with no view of NixOS
#      config, so with the patches off you would get an unlabelled blank lane, which is
#      cosmetic and still less noise than the label was.
#
# Presentation only, everywhere. The workspace still exists: `niri msg workspaces` reports
# it, Mod+Page_Down reaches it, dragging a window below the last lane still lands on it
# (as a fresh workspace, via insert_position's NewAt arm), and the niri-desktops plugin
# still consumes it to mint anchors and lanes. Nothing in the workspace model moved.
#
# Overlay-with-patch, the same shape as srgb-clamp/ and noctalia-lane-rename/. The patches
# are written against niri 26.04 and noctalia-shell 4.7.7; a nixpkgs bump that breaks
# either fails the build loudly, which is what the Airlock pipeline is for. The noctalia
# one stacks with noctalia-lane-rename's patch to the same file and lands with a line
# offset; see its header. Rollback: set this option false and rebuild for stock niri and
# stock noctalia-shell. Both .nix and both .patch files must be git-added or the flake
# cannot see them (README.md §10).
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.hideSpareLane.enable =
        lib.mkEnableOption "hiding niri's trailing empty workspace until it is focused (patches niri and noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.hideSpareLane.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./niri-hide-spare-lane.patch ];
            });
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./workspace-hide-spare-lane.patch ];
            });
          })
        ];
      };
    };
}
