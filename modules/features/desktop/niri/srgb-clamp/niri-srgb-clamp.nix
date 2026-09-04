# Desktop-wide sRGB gamut clamp for the wide-gamut LG panel, by patching niri to program
# the KMS color pipeline. Design and live results: subsystems/color-management/srgb-clamp-*.md.
#
# Why a patch + overlay: only the DRM master may write these properties and niri holds it,
# so the clamp has to come from inside niri. programs.niri installs pkgs.niri, so an
# overlay override is enough.
#
# The pipeline deliberately never touches REGAMMA:
#   DEGAMMA_LUT (decode) -> CTM (gamut matrix) -> GAMMA_LUT (re-encode composed with the
#   client/night-light/warm-layer ramp inside niri's GammaProps::set_gamma)
# NV_CRTC_REGAMMA_LUT takes priority over GAMMA_LUT while set, and setting it silently
# kills the night light. Keep GAMMA_LUT as the single writer.
#
# The two 1-D stages carry the PANEL's measured response, not the sRGB curve: the glass
# does not decode with sRGB's piecewise curve, so re-encoding with it hands the panel
# values it will not turn into the light the CTM asked for. The cost of getting that wrong
# is shadow neutrality, not gamut: measured on glass, the sRGB curve drifts the gray ramp
# up to 0.0120 delta u'v' warm below code 48 where the measured one holds 0.0007-0.0023,
# while the 43-patch ColorChecker mean is the same either way. Derivation, the measured
# knots, and that session: the results doc.
#
# ~/.config/niri/srgb-clamp-mode selects the mode at runtime, read on every apply (surface
# build and session resume, so a VT switch re-reads it). Missing file = full clamp. The
# other modes are per-stage probes; see the patch and the results doc.
#
# ~/.config/niri/srgb-clamp-response selects the transfer curve the same way: missing or
# `measured` = the panel's own, `srgb` = the curve that shipped before it. Both curves in
# one session on one panel state is the only honest way to compare them.
#
# Known ceiling, measured 2026-08-23: the clamp desaturates sRGB green by adding a little
# red and blue, and only ~68% of that light arrives, because on this panel a dim channel
# emits about HALF as much beside a channel at full drive as it does alone. Handing the
# panel the clamp's own output codes with the clamp off reproduces the clamp-on green to
# d_xy 0.0003, so this pipeline delivers exactly what it asks for and the shortfall is in
# the glass. Do not chase it in here: the lead is an in-panel enhancement to be turned off
# on the monitor's own buttons, and the colour-management results doc carries the evidence.
#
# Some boots come up with every color property stored but inert at scanout, undetectably
# (read-back lies). A VT switch does not re-arm it; only a real modeset does. The HM half
# below ships a login oneshot that off/on-cycles each physical output once niri's IPC
# answers, costing a short blink so no boot can stay dead.
#
# The patch is source-only, so cargoHash stays valid. Rebuilding niri costs a few minutes.
#
# Rollback: my.desktop.niri.srgbClamp.enable = false, rebuild, stock niri returns. The
# patch is referenced by a path literal, so both this module and niri-srgb-clamp.patch
# must be git-added or the flake cannot see them.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.srgbClamp.enable =
        lib.mkEnableOption "the niri sRGB gamut clamp (patches niri; Phase 2 applies the derived gamut matrix in linear light)";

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
  # environment. The osConfig read uses an `or` default for the standalone HM path,
  # where the clamp is never on.
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      clampOn = osConfig.my.desktop.niri.srgbClamp.enable or false;
      # `or` default for the standalone HM path, like clampOn.
      park = osConfig.my.desktop.niri.parkingOutput or "DP-1";

      # Waits for niri's IPC and at least one physical output, then off/on-cycles each
      # output EXCEPT the workspaces parking output. That exclusion is load-bearing twice
      # over: the parked output has no viewer whose scanout needs arming, and cycling an
      # output off makes niri evacuate its lanes, which would dump every hidden
      # workspace onto the real display at login.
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
              names="$(jq -r 'keys[] | select(. != "${park}")' <<<"$outs")"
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
        # The mode file is runtime state (device-manager writes it) and was never in the
        # repo, so a fresh home came up with no file, which the patch reads as a bare
        # clamp: no warmth in the CTM, gamma-hold's ramp warming the desktop instead, and
        # the pointer, baked for the CTM split, warmed twice into orange (2026-09-03).
        # Seed `warm`, the 24/7 state, when the file is absent; never overwrite, so the
        # dial and the probe modes keep working.
        home.activation.srgbClampModeSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          mode="''${XDG_CONFIG_HOME:-$HOME/.config}/niri/srgb-clamp-mode"
          if [ ! -e "$mode" ]; then
            ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$mode")"
            printf 'warm\n' > "$mode"
          fi
        '';

        systemd.user.services.niri-srgb-scanout-revive = {
          Unit = {
            Description = "Re-arm KMS color-prop scanout with a full modeset (niri session)";
            PartOf = [ "graphical-session.target" ];
            # graphical-session.target is reached by EVERY desktop, not just this one, so a
            # unit wanted by it starts under any of them. niri is the only desktop installed
            # as of 2026-08-27, which makes this defensive rather than load-bearing today --
            # it stopped being load-bearing when Plasma was removed, and it earned its place
            # while Plasma was here: the whole niri stack came up over Plasma's panel.
            # Kept because the failure it prevents is silent and the cost is one line.
            ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
            # Belt and braces, because the condition alone is not sound: it reads the
            # systemd USER MANAGER environment, and that manager outlives the session. If a
            # different desktop fails to overwrite XDG_CURRENT_DESKTOP the stale "niri" is
            # still there and the condition passes. Requisite checks live state instead --
            # it fails the unit when niri.service is not ALREADY active and, unlike
            # Requires, never starts it. niri.service is Before=graphical-session.target, so
            # it is always active by the time these run in a real niri session.
            Requisite = [ "niri.service" ];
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
