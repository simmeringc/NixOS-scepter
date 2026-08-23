# Session list in the media panel: every live MPRIS player as a directly controllable
# row - Chrome's media-hub model - under the stock single-player card. The patch header
# (media-session-list.patch) carries the design; the short version: with several things
# playing at once, each row pauses/resumes ITS player in place, clicking a row promotes
# it to the big card, playing sessions sort first, and the box hides entirely with zero
# or one player. Dead players are deliberately absent - MPRIS cannot control a player
# that quit, so a "recently played" row could only relaunch an app.
#
# Overlay-with-patch, the same shape as noctalia-lane-rename/. Written against
# noctalia-shell 4.7.7; a nixpkgs bump that breaks it fails the build loudly, which the
# Security Manager pipeline catches before a switch. Rollback: set the option false and rebuild.
# Both this file and the .patch must be git-added or the flake cannot see them.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.mediaSessions.enable =
        lib.mkEnableOption "the media panel's multi-player session list (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.mediaSessions.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./media-session-list.patch ];
            });
          })
        ];
      };
    };
}
