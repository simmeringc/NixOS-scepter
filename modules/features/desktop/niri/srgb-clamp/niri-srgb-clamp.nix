# Desktop-wide sRGB gamut clamp for the wide-gamut LG panel, done by patching niri to
# program the KMS color pipeline. See docs/srgb-color-management_*.md for the design and
# docs/srgb-color-management-results_07-05-26.md for the July post-mortem + resume.
#
# Why a patch + overlay: niri has no colour management and no way in from the outside (only
# the DRM master may write these properties, and niri holds it), so the clamp has to come
# from niri itself. programs.niri (nixpkgs) installs pkgs.niri, so overriding the niri
# attribute in an overlay is enough.
#
# RESUMED 2026-08-07. The July Phase 2 pipeline (DEGAMMA -> CTM -> NV_CRTC_REGAMMA) looked
# inert because NV_CRTC_REGAMMA_LUT and GAMMA_LUT feed the SAME hardware OLUT (last writer
# wins, per NVIDIA open-gpu-kernel-modules nvEvoSetLUTContextDma): the Noctalia night light
# writes GAMMA_LUT right after login and silently clobbers the sRGB re-encode, while the
# property read-back keeps showing our blob. The fixed pipeline never touches REGAMMA:
#   DEGAMMA_LUT (sRGB decode) -> CTM (§8 gamut matrix) -> GAMMA_LUT (sRGB OETF composed
#   with the client/night-light ramp inside niri's GammaProps::set_gamma)
# so GAMMA_LUT has exactly one writer and the night light keeps working (its ramp is
# composed on top of the re-encode).
#
# The patch reads a runtime mode file, ~/.config/niri/srgb-clamp-mode, on every apply
# (surface build AND session resume, which a VT switch triggers), so probe modes can be
# flipped live: write the mode, VT-switch away and back, look. No rebuild, no relogin.
# Modes: clamp (default when the file is missing; the fix), off, phase2 (the July
# pipeline), clamp-plane (decode via NV_PLANE_DEGAMMA_LUT, the contingency if the CRTC
# DEGAMMA_LUT does not reach scanout), and per-stage probes ctm-swap / degamma-invert /
# regamma-invert / plane-degamma-invert (each programs ONLY its stage with an unmissable
# matrix/inverted ramp; unchanged screen = that stage is not live at scanout).
# Journal: `journalctl -b 0 | grep srgb-clamp` shows the applied mode + per-stage results.
#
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
      options.my.desktop.niri.srgbClamp.enable =
        lib.mkEnableOption "the niri sRGB gamut clamp (patches niri; Phase 2 applies the §8 matrix in linear light)";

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
