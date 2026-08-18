# Tray capsule padding: make the system tray read as a group, like every other widget.
#
# The stock Tray widget already draws ONE capsule behind all its icons, which is the
# grouping we want: however many programs are showing an icon, they sit together on a
# single gunmetal capsule rather than floating loose. What it does not do is pad that
# capsule. capsulePadding is 0 upstream, so the background hugs the icons edge to edge
# while SystemMonitor, Clock, Volume and the first-party sc-* plugins all pad by
# marginM a side. With one icon showing, the tray therefore looked tighter and smaller
# than the capsule beside it, which reads as a rendering fault rather than a group.
#
# Separate from noctalia-tray.nix on purpose, the same split as noctalia-lane-rename vs the
# desktops plugin it serves: that file owns tray BEHAVIOR (drawer off, placement next
# to the privacy dot) through Noctalia's own settings, this one owns how the widget
# RENDERS and can only do it by patching. Different mechanisms, different risk, so
# different files.
#
# Overlay-with-patch, same shape as srgb-clamp/ and noctalia-lane-rename/. The patch is
# written against noctalia-shell 4.7.7; a nixpkgs bump that breaks it fails the build
# loudly, which is exactly the failure mode the Airlock pipeline exists to catch before
# a switch. Rollback: drop the host flip and rebuild for stock noctalia-shell. Both this
# file and the .patch must be git-added or the flake cannot see them (README.md §10).
#
# Gated behind an option and flipped by the host, the convention this repo uses for
# every patch rather than for ordinary features: a patch is the thing most likely to
# need turning off in a hurry.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.trayGroup.enable =
        lib.mkEnableOption "pad the Noctalia system tray capsule so tray icons read as one group (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.trayGroup.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./tray-capsule-padding.patch ];
            });
          })
        ];
      };
    };
}
