# The wlsunset engine of the warm layer: Noctalia's built-in night light, kept as the
# FALLBACK. The primary engine is gamma-hold (warm-layer/warm-layer.nix), which holds two
# axes instead of one; read that module's header first, it owns the layer model and the
# state file this one obeys.
#
# Why fallback and not primary. wlsunset moves along a single fixed temperature curve, and
# tint is perpendicular to that curve. Its best match to the MacBook's lived white (input
# 3144) landed x exactly and missed y by +0.0072 - a green cast, visible in a side-by-side
# of whites, and structural rather than a tuning miss. Per-channel multipliers fixed it.
# The dial stays because it is the engine every other machine understands, and because
# temperature is the thing a person means when they say "warmer".
#
# Kelvin here is wlsunset INPUT, not panel output: 3144 in measures ~2760 K out on this
# calibrated base. Retune with a meter, not by picking round numbers, and note the meter
# has left; the lived-white doc records what is still possible without it.
#
# This file does two things, the same "repo drives Noctalia" pattern as the wallpaper and
# color-scheme pushes in niri-session.nix:
#
#   1. Put wlsunset on PATH. It is Noctalia's night-light BACKEND, not ours to run:
#      Noctalia checks `command -v wlsunset` and refuses to enable night light without it,
#      and its NightLightService `pkill -x wlsunset` on startup would kill any wlsunset we
#      ran ourselves.
#   2. Sync Noctalia's night-light settings FROM ~/.config/niri/warm-layer at each login.
#      Enabled only when that file names this engine; disabled otherwise, because two
#      gamma clients cannot share an output and gamma-hold is the one holding it. The
#      temperature and the forced-schedule keys are seeded either way, so switching the
#      engine at runtime lands on the measured value rather than on Noctalia's default.
#
# WHAT CHANGED 2026-08-21: this file used to force the night light ON at every login, back
# when it was the only engine. That made a relogin silently replace the meter-exact white
# with the tinted approximation - the lived-white doc had to document the swap as expected
# behavior. Now the state file decides and a relogin reproduces whatever was last chosen.
#
# How "constant temperature" maps to Noctalia's model (Services/Location/NightLightService.qml):
# with `forced = true` Noctalia runs `wlsunset -t nightTemp -T dayTemp -S 23:59 -s 00:00 -d 1`,
# i.e. the schedule is pinned so it is always in the night phase. So enabled + forced +
# nightTemp yields a steady temperature, time- and location-independent. dayTemp is
# irrelevant in forced mode. The 3144K GNOME Night Light in desktop/gnome/gnome-dconf.nix
# is the same number for the other workspace; change both together.
#
# There is no IPC verb to SET the temperature (the nightLight IPC target only exposes
# `toggle()`), so the reproducible path is a jq MERGE into Noctalia's app-managed
# settings.json that preserves every other key, written atomically. Noctalia watches that
# file (watchChanges=true) and reloads, so a change applies live.
#
# The repo wins on every login: set the warmth through device-manager or the state file,
# not in Noctalia's UI, which is reasserted next login.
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
      warm = osConfig.my.desktop.niri.warmLayer or { };
      nightTemp = warm.nightTemp or "3144";

      # Merge the night-light keys into Noctalia's settings.json (concern 2). Retries
      # because the file is created by Noctalia on first run and may not exist the instant
      # this oneshot fires; waits up to 30s for it. Idempotent: exits early when already
      # correct, so a shell restart does not needlessly rewrite the file. Merges (does not
      # overwrite) so the ~two dozen other keys survive, and writes via a temp file in the
      # same directory so the replace is an atomic rename. Gives up quietly if Noctalia
      # never writes its settings.
      setNoctaliaNightLight = pkgs.writeShellApplication {
        name = "noctalia-set-nightlight";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          state="''${XDG_CONFIG_HOME:-$HOME/.config}/niri/warm-layer"
          temp="${nightTemp}"

          # This engine runs only when the state file names it, and the file may carry the
          # temperature with it (`night-light 3300`), which then wins over the declared
          # default - that is how a temperature chosen at runtime survives a relogin.
          # Missing file means the measured gamma-hold default, which is not this engine.
          want=false
          if [ -r "$state" ]; then
            read -r engine arg _ <<<"$(head -n1 "$state" | tr -d '\r')" || true
            if [ "''${engine:-}" = "night-light" ]; then
              want=true
              case "''${arg:-}" in
                "" | *[!0-9]*) ;;
                *) temp="$arg" ;;
              esac
            fi
          fi

          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq -r --argjson w "$want" --arg t "$temp" \
                    '.nightLight | (.enabled == $w and .forced and (.autoSchedule | not) and .nightTemp == $t)' \
                    "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson w "$want" --arg t "$temp" \
                   '.nightLight.enabled = $w
                  | .nightLight.forced = true
                  | .nightLight.autoSchedule = false
                  | .nightLight.nightTemp = $t' "$settings" > "$tmp" 2>/dev/null; then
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
        # wallpaper and color-scheme syncs in niri-session.nix: runs once the shell is up
        # and re-runs whenever it restarts. RemainAfterExit keeps it "active" after
        # success. device-manager does not restart this unit when it switches engines - it
        # writes the settings merge itself, live, because waiting for a login to change
        # the screen is not a control panel.
        systemd.user.services.noctalia-nightlight = {
          Unit = {
            Description = "Sync Noctalia's night light to the warm-layer state file (niri session)";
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
