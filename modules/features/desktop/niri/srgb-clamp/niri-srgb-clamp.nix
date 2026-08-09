# Desktop-wide sRGB gamut clamp for the wide-gamut LG panel, done by patching niri to
# program the KMS color pipeline. See docs/srgb/srgb-color-management_*.md for the design and
# docs/srgb/srgb-color-management-results_07-05-26.md for the July post-mortem + resume.
#
# Why a patch + overlay: niri has no colour management and no way in from the outside (only
# the DRM master may write these properties, and niri holds it), so the clamp has to come
# from niri itself. programs.niri (nixpkgs) installs pkgs.niri, so overriding the niri
# attribute in an overlay is enough.
#
# WORKING as of 2026-08-08: the probe session (results doc §11.1-§11.2) verified every
# stage live at scanout, and the off<->clamp A/B shows a clear desktop-wide desaturation.
# Steady state = clamp. NOTE the July clobber theory was REFUTED live: with both
# properties holding blobs, hardware scans out NV_CRTC_REGAMMA_LUT and IGNORES GAMMA_LUT
# (priority while set, not last-writer-wins as first read from nvEvoSetLUTContextDma).
# REGAMMA stays abandoned for the reverse reason: while set it silently kills the night
# light. The pipeline never touches REGAMMA:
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
# BORN-DEAD BOOTS + the revive oneshot (2026-08-08, results doc §11.4): some boots come up
# with every color prop stored correctly but inert at scanout: clamp, night light, even a
# ctm-swap probe are all invisible, with nothing in the kernel log and identical journals to
# a working boot. VT-switch restore does NOT re-arm the hardware; a real full modeset does
# (`niri msg output <name> off` then `on`, ~3s of black). Both §11.3 runtime-event suspects
# were cleared live (DP input hot-swap survived; vkms-late restart cannot rip the module
# out, it has no ExecStop and niri holds a refcount), so the trigger is a boot-time race
# inside the driver. Since the dead state is undetectable from software (read-back lies),
# the homeManager half below ships a login oneshot that off/on-cycles each physical output
# once niri's IPC answers: every login pays a short blink, no boot can stay born-dead. The
# cycle itself re-applies the mode file via the rebuilt surface, so ordering vs the clamp
# apply does not matter.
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

  # The born-dead-boot revive oneshot (see header). Home Manager class because it is a user
  # session concern: it needs NIRI_SOCKET, which niri exports into the systemd user
  # environment. The osConfig read uses an `or` default for the standalone HM path
  # (README.md §5.4), where the clamp is never on.
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      clampOn = osConfig.my.desktop.niri.srgbClamp.enable or false;

      # Waits for niri's IPC and at least one physical output, then off/on-cycles each
      # non-Virtual output (Virtual-1 is the vkms parking display, no scanout to arm).
      # The socket fallback glob covers launches outside a niri-spawned environment
      # (e.g. a manual re-run over SSH). Gives up quietly after 60s so a weird
      # session never fails the login.
      reviveScript = pkgs.writeShellApplication {
        name = "niri-srgb-scanout-revive";
        runtimeInputs = [
          pkgs.niri
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          if [ -z "''${NIRI_SOCKET:-}" ]; then
            for sock in "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"/niri.*.sock; do
              if [ -S "$sock" ]; then
                NIRI_SOCKET="$sock"
                export NIRI_SOCKET
                break
              fi
            done
          fi
          names=""
          for _ in $(seq 1 60); do
            if outs="$(niri msg --json outputs 2>/dev/null)"; then
              names="$(jq -r 'keys[] | select(startswith("Virtual") | not)' <<<"$outs")"
              [ -n "$names" ] && break
            fi
            sleep 1
          done
          [ -n "$names" ] || exit 0
          while IFS= read -r name; do
            niri msg output "$name" off
            sleep 2
            niri msg output "$name" on
          done <<<"$names"
        '';
      };
    in
    {
      config = lib.mkIf clampOn {
        systemd.user.services.niri-srgb-scanout-revive = {
          Unit = {
            Description = "Re-arm KMS color-prop scanout with a full modeset (niri session)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${reviveScript}/bin/niri-srgb-scanout-revive";
          };
        };
      };
    };
}
