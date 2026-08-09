# Right-click rename for the workspace pills (lanes): patches Noctalia's stock
# Workspace bar widget to add a "Rename workspace" item to the context menu that
# already opens on pill right-click (grouped mode). The item hands the pill's
# workspace idx to the niri-desktops plugin over IPC (renameLane), where everything
# real lives: validation (workspace NAMES are that plugin's key space, so a raw
# `niri msg` rename of a desk:* shape would corrupt desktop membership and park the
# lane on the invisible output), bookkeeping migration (foreignMembers, lastFocused,
# laneOrder), and the exclusive-grab editor with its top-left mirror card. See the
# "lane rename" section in niri-desktops/plugin/Main.qml.
#
# Overlay-with-patch, same shape as srgb-clamp/niri-srgb-clamp.nix. The patch is
# written against noctalia-shell 4.7.7; a nixpkgs bump that breaks it fails the
# build loudly, which is exactly the failure mode the Airlock pipeline exists to
# catch before a switch. Rollback: drop the host flip and rebuild for stock
# noctalia-shell. Both this file and the .patch must be git-added or the flake
# cannot see them (README.md §10).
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
              patches = (old.patches or [ ]) ++ [ ./workspace-rename-menu.patch ];
            });
          })
        ];
      };
    };
}
