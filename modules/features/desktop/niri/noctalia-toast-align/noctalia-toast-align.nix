# Notification toast aligned to the window grid (patches noctalia-shell).
#
# Stock floats the toast card marginM (9) below the bar and from the screen's side
# edge — tied to neither the bar nor the compositor's spacing, so it cut into the
# band between the bar and the focused window and started nowhere in particular.
# The patch beside this file replaces those offsets with 16, niri's layout gap:
# the card's top edge lands exactly on the focused window's top line and its side
# edge sits on the same gutter the windows use.
#
# 16 is niri's DEFAULT gap; config.kdl does not declare gaps, so the compositor
# and this patch agree by inheritance. If a `gaps` line is ever added to
# config.kdl with a different value, this constant must move with it — the patch
# header says the same.
#
# Overlay-with-patch, same shape as noctalia-tray-group/. Written against
# noctalia-shell 4.7.7; a nixpkgs bump that breaks it fails the build loudly,
# which is the failure mode the Airlock pipeline exists to catch before a switch.
# Rollback: drop the host flip and rebuild. Both this file and the .patch must be
# git-added or the flake cannot see them (README.md §10).
#
# Gated behind an option and flipped by the host, the convention this repo uses
# for patches: a patch is the thing most likely to need turning off in a hurry.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.toastAlign.enable =
        lib.mkEnableOption "align the Noctalia notification toast with the niri window grid (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.toastAlign.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./toast-align.patch ];
            });
          })
        ];
      };
    };
}
