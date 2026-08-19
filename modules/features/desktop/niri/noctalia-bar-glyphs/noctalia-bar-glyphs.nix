# Bar glyphs back at their pre-compact size (patches noctalia-shell).
#
# noctalia-bar-density.nix took the bar to compact (capsules 25 -> 21) so every
# capsule matches the workspace pills; the stock glyphs are sized as ratios of
# capsuleHeight and shrank with it, while the custom sc- plugin icons are a fixed
# 13pt and did not. The patch beside this file rescales the two stock ratios by
# 25/21 (0.48 -> 0.62 for pill/circle icons, 0.65 -> 0.80 for tray app icons), so
# every icon on the bar renders at its old size inside the smaller capsules and
# the right cluster carries one icon size again. See the patch header for the
# arithmetic.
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
      options.my.desktop.niri.barGlyphs.enable =
        lib.mkEnableOption "restore pre-compact bar glyph sizes under the compact density (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.barGlyphs.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./bar-glyph-size.patch ];
            });
          })
        ];
      };
    };
}
