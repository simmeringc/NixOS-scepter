# niri color-temperature (f.lux equivalent), held at a constant 3144K all day, driven by
# Noctalia's BUILT-IN night light rather than our own wlsunset service.
#
# Why 3144: meter-derived 2026-08-20 so the desktop's composite white (calibrated base +
# this ramp) lands on the MacBook's LIVED white — True Tone plus the operator's f.lux,
# read off the Mac itself that evening under a mini-LED spectral correction:
# (0.4557, 0.4108), ~2760K, 41.8 cd/m2. At 3144 the meter read (0.4552, 0.4180) at
# 41.1 cd/m2: x and luminance on target, y +0.0072 because wlsunset's curve runs slightly
# greener than f.lux's at this depth. A True-Tone-only match (5376) lived for one hour
# until the f.lux share was measured; the derivation is recorded in the color-management
# results doc under "The lived warmth, derived".
# Kelvin values here are wlsunset INPUT, not panel output (3144 in = ~2760K out on this
# base); retune with the meter, not by picking round numbers.
#
# Noctalia (the niri session shell) ships a night light that itself shells out to wlsunset.
# So this file does two things, the same "repo drives Noctalia" pattern as the wallpaper and
# color-scheme pushes in niri-session.nix (concerns 5 and 6):
#
#   1. Put wlsunset on PATH. It is Noctalia's night-light BACKEND, not ours to run: Noctalia
#      checks `command -v wlsunset` and refuses to enable night light without it, and its
#      NightLightService `pkill -x wlsunset` on startup would kill any wlsunset we ran
#      ourselves. (This replaces the previous approach, a standalone wlsunset systemd service;
#      that fought Noctalia and is gone.)
#   2. Push a constant-3144K night light into Noctalia's settings on each login. Unlike
#      wallpaper/color-scheme there is no IPC verb to SET the temperature (the nightLight IPC
#      target only exposes `toggle()`), so the reproducible path is to merge the desired keys
#      into Noctalia's app-managed settings.json: a jq MERGE that preserves
#      every other key, written atomically. Noctalia watches that file (watchChanges=true) and
#      reloads, so the change applies live; worst case it applies on the next shell start.
#
# How "constant 3144K" maps to Noctalia's model (Services/Location/NightLightService.qml):
# with `forced = true` Noctalia runs `wlsunset -t nightTemp -T dayTemp -S 23:59 -s 00:00 -d 1`,
# i.e. the schedule is pinned so it is always in the night phase. So enabled + forced +
# nightTemp 3144 yields a steady 3144K, time- and location-independent. dayTemp is irrelevant
# in forced mode. This matches the 3144K GNOME Night Light in desktop/gnome/gnome-dconf.nix;
# change both together to keep the two desktops in sync.
#
# The repo wins on every login: set the warmth here, not in Noctalia's UI (a UI change is
# reasserted next login). Gated on the niri desktop; the osConfig read uses an `or` default
# for the standalone Home Manager path, like the other niri modules.
#
# SUPERSEDED IN SPIRIT 2026-08-21, kept as the login fallback: wlsunset's one-axis dial
# cannot fix the measured y +0.0072 tint miss, so the lived white is now held by
# gamma-hold (color-management tools, per-channel multipliers R 1.0 / G 0.7013 /
# B 0.4337, meter-exact vs the Mac). That runs as a transient unit tonight and dies at
# logout; THIS seed then restores forced-3144 wlsunset, which is the close-but-tinted
# fallback. The replacement module (package gamma-hold + user service + retire this
# seed) is queued for the next rebuild day alongside the green LUT patch.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Merge the constant-3144K night light into Noctalia's settings.json (concern 2). Retries
      # because the file is created by Noctalia on first run and may not exist the instant this
      # oneshot fires; waits up to 30s for it. Idempotent: exits early if already correct, so a
      # shell restart does not needlessly rewrite the file. Merges (does not overwrite) so the
      # ~two dozen other keys survive, and writes via a temp file in the same directory so the
      # replace is an atomic rename. Gives up quietly if Noctalia never writes its settings.
      setNoctaliaNightLight = pkgs.writeShellApplication {
        name = "noctalia-set-nightlight";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              # Already a forced 3144K night light? Nothing to do.
              if [ "$(jq -r '.nightLight | (.enabled and .forced and (.autoSchedule | not) and .nightTemp == "3144")' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '.nightLight.enabled = true
                   | .nightLight.forced = true
                   | .nightLight.autoSchedule = false
                   | .nightLight.nightTemp = "3144"' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                exit 0
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        # wlsunset is Noctalia's night-light backend (see header, concern 1), not run by us.
        home.packages = [ pkgs.wlsunset ];

        # Oneshot bound to noctalia-shell (see header, concern 2), the same shape as the
        # wallpaper and color-scheme syncs in niri-session.nix: runs once the shell is up and
        # re-runs whenever it restarts. RemainAfterExit keeps it "active" after success.
        systemd.user.services.noctalia-nightlight = {
          Unit = {
            Description = "Set Noctalia night light to a constant 3144K (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaNightLight}/bin/noctalia-set-nightlight";
          };
        };
      };
    };
}
