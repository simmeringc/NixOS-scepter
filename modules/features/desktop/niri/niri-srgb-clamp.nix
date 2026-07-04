# Desktop-wide sRGB gamut clamp for the wide-gamut LG panel, done by patching niri to
# program the CRTC Color Transformation Matrix (CTM). See docs/srgb-color-management_*.md
# for the full design; this module is the §6 "patch niri" track.
#
# Why a patch + overlay: niri has no colour management and no way in from the outside (only
# the DRM master may write the CTM, and niri holds it), so the clamp has to come from niri
# itself. programs.niri (nixpkgs) installs pkgs.niri, so overriding the niri attribute in an
# overlay is enough: the patch adds a CtmProps path mirroring niri's existing GammaProps and
# sets the CRTC CTM at surface build (and re-applies on VT-switch). It touches only the CTM
# property, so the GPU-side 3100K night light (GAMMA_LUT, via Noctalia -> wlsunset) keeps
# working untouched.
#
# STATUS: Phase 0 probe. The bundled patch programs an OBVIOUS R<->B swap test matrix, not the
# real gamut matrix, to answer the one open question cheaply: does NVIDIA 595 actually honor a
# CRTC CTM set this way? Enable it, rebuild, log out and back in, and look:
#   - whole screen's reds and blues swap  -> the CTM is honored; swap in the real §8 matrix.
#   - no change                           -> NVIDIA drops the legacy-set property; the patch
#                                            must fold the CTM into niri's atomic commit.
# The patch is source-only (no Cargo.lock change), so cargoHash stays valid and there is no
# hash churn. Rebuilding niri from source costs a few minutes per build.
#
# Rollback: set my.desktop.niri.srgbClamp.enable = false (or drop the host flip) and rebuild;
# the next build restores stock nixpkgs niri. Reminder: the patch file is referenced by a
# path literal, so both this module and niri-srgb-clamp.patch must be git-added for the flake
# to see them (README.md; new files are invisible to the build until tracked).
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.srgbClamp.enable = lib.mkEnableOption (
        "the niri CTM sRGB gamut clamp (patches niri; Phase 0 ships an R<->B swap test matrix)"
      );

      config = lib.mkIf config.my.desktop.niri.srgbClamp.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./niri-srgb-clamp.patch ];
            });
          })
        ];
      };
    };
}
