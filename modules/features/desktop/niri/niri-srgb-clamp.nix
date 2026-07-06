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
# PARKED 2026-07-05: built through Phase 2 and verified live in hardware, but the visible payoff is
# marginal and the delivery is brittle, so it is disabled (host flip = false) to reset to stock niri
# colors. The code below stays in-tree, dormant. Retro + resume guide:
# docs/srgb-color-management-results_07-05-26.md.
#
# STATUS: Phase 2 (linear-light). Phase 1 (CTM only, in gamma-encoded space) was verified live and
# byte-exact in hardware but removed only ~10% of the oversaturation on this panel, because a gamut
# matrix applied to sRGB-encoded values barely moves the desaturating cross-channel terms. Phase 2
# wraps the same CTM in sRGB decode/encode 1-D LUTs so the matrix acts in linear light, which lands
# on the sRGB target: DEGAMMA_LUT (sRGB EOTF, encode->linear) -> CTM -> NV_CRTC_REGAMMA_LUT (sRGB
# OETF, linear->encode). REGAMMA (an NVIDIA-specific CRTC prop, otherwise unused) holds the re-encode
# so the wlsunset night light keeps GAMMA_LUT to itself. All three are set out-of-band the same way,
# which the Phase 0 R<->B probe (and a live 1000K GAMMA_LUT flip) proved NVIDIA 595 honors.
# EMPIRICAL: the NVIDIA REGAMMA transfer-function semantics (NV_CRTC_REGAMMA_TF {Default,Linear,PQ})
# and pipeline order are the one unknown; TF is left at Default (LUT-applied). If the screen comes up
# too dark, REGAMMA is not honoring the LUT under Default and TF likely needs Linear.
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
        "the niri sRGB gamut clamp (patches niri; Phase 2 applies the §8 matrix in linear light)"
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
