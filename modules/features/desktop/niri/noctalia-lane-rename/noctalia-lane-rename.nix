# In-place rename for the workspace pills (lanes): patches Noctalia's stock Workspace
# bar widget so right-clicking a pill turns it into a text field reading
# "<index> - <name>", no menu in between - the same gesture as right-clicking a desktop
# pill in the plugin's overview strip. The widget only
# paints; it calls startLaneRename on the niri-desktops plugin instance and mirrors
# that plugin's exclusive-grab capture editor. Everything real lives there: validation
# (workspace NAMES are that plugin's key space, so a raw `niri msg` rename of a desk:*
# shape would corrupt desktop membership and park the lane on the invisible output),
# bookkeeping migration (foreignMembers, lastFocused, laneOrder), and the display name
# the pill draws. See the "lane rename" section in niri-desktops/plugin/Main.qml.
#
# Overlay-with-patch, same shape as srgb-clamp/niri-srgb-clamp.nix. The patch is
# written against noctalia-shell 4.7.7; a nixpkgs bump that breaks it fails the
# build loudly, which is exactly the failure mode the Airlock pipeline exists to
# catch before a switch. Rollback: drop the host flip and rebuild for stock
# noctalia-shell. Both this file and the .patch must be git-added or the flake
# cannot see them.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.laneRename.enable =
        lib.mkEnableOption "right-click rename on the stock Workspace pills (patches noctalia-shell's context menu)";

      config = lib.mkIf config.my.desktop.niri.laneRename.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [
                ./workspace-rename-menu.patch
                # After the rename patch: its hunks are written against the
                # renamed pill (shared MouseArea, laneEditor plumbing).
                ./workspace-drag-reorder.patch
              ];
            });
          })
        ];
      };
    };
}
