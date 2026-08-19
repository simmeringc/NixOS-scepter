# Where this machine is, as far as Noctalia is concerned. Feeds the weather card in the
# calendar panel, any weather widget, and sunrise/sunset if the color scheme is ever put on
# location scheduling. Nothing else uses it: the clock is the system clock in the system time
# zone (base/locale.nix), and the night light runs forced, which is time- and
# location-independent by construction (noctalia-nightlight.nix).
#
# NOTHING HERE ASKS A SERVICE WHERE THIS MACHINE IS. Noctalia normally resolves a city NAME
# into coordinates by calling api.noctalia.dev/geocode, and can instead ask
# api.noctalia.dev/geolocate to derive the city from the source IP
# (Services/Location/LocationService.qml). Both are avoided, by declaring the coordinates:
#
#   1. The coordinates are seeded straight into Noctalia's location cache, and the city is
#      written into settings.json in the same pass. Its geocode runs only when the cache has
#      no coordinates or its cached name disagrees with the settings (updateLocation), so two
#      files that already agree mean the geocode never fires, on this machine or a fresh one.
#      This unit therefore runs BEFORE noctalia-shell: that cache is read once at startup and
#      is not watched for changes, unlike settings.json.
#
#      That asymmetry is also why CHANGING the city needs a shell restart rather than a live
#      write. A running shell holds the old cache in memory and will not re-read it, so a new
#      name arriving in settings.json is read as a location change and geocoded. Stop the
#      shell, switch, start it: this unit then re-seeds both files before anything compares
#      them. The noctalia-location-set skill drives exactly that order.
#   2. The city name goes over IPC (`location set`) once the shell is up, the same
#      push-on-login shape as the wallpaper and color scheme in niri-session.nix. It is what
#      the weather card labels itself with, and it has to match the seeded cache name or the
#      mismatch is itself a reason to geocode.
#   3. Auto-locate is pinned OFF in the same script, by a jq MERGE into the app-managed
#      settings.json (README.md §6.3), since no IPC verb reaches it. Left on, it would GET
#      api.noctalia.dev/geolocate every 30 minutes and assign the IP-derived city back over
#      the declared one. Pinning it is what makes these coordinates authoritative rather than
#      a default that a UI toggle can retire.
#
# What still leaves the machine, with weather enabled: a forecast request to
# api.open-meteo.com every 30 minutes carrying the coordinates below. That is not a lookup
# (it is told where to look, it does not answer where you are), but it is a request. Turning
# off weather in Noctalia's settings stops it and stops every other weather element.
#
# Coordinates are strings, matching how Noctalia stores them, and to keep Nix from reformatting
# a float. City-center coordinates are the right precision: the weather service snaps them to
# its own grid anyway, so extra decimals only sharpen what the request discloses.
#
# Leaving latitude and longitude empty is supported and means the old behavior: the city name
# is geocoded once, over the network, and cached.
#
# The rest of Noctalia's `location` settings block is unrelated preference state (temperature
# unit, calendar layout, weather toggles) and stays app-managed.
#
# The repo wins on every login: set the city here, not in Noctalia's Settings > Region panel,
# because a UI change is reasserted at the next login. Gated on the niri desktop; the osConfig
# reads use `or` defaults for the standalone Home Manager path (README.md §5.4).
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      # Declared here rather than in the desktop-neutral options.nix for the same reason as
      # my.desktop.niri.colorScheme (niri.nix): only the Noctalia session consumes it.
      options.my.desktop.niri.location = {
        city = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "Boulder, Colorado";
          description = "City Noctalia labels the weather with, pushed over IPC on each niri login. Empty leaves Noctalia's location untouched.";
        };

        # Free text rather than a float: Noctalia stores these as strings, and a Nix float
        # would arrive with its own formatting. Both must be set for the cache seed to happen.
        latitude = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "40.015";
          description = "Latitude seeded into Noctalia's location cache, in decimal degrees, so the city name is never geocoded over the network. Empty falls back to geocoding.";
        };

        longitude = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "-105.271";
          description = "Longitude seeded into Noctalia's location cache, in decimal degrees, negative for west. Empty falls back to geocoding.";
        };
      };
    };

  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      city = osConfig.my.desktop.niri.location.city or "";
      latitude = osConfig.my.desktop.niri.location.latitude or "";
      longitude = osConfig.my.desktop.niri.location.longitude or "";
      coordinatesDeclared = latitude != "" && longitude != "";

      # Concern 1: put the coordinates in the cache before the shell reads it. Idempotent on
      # the NAME and on the coordinates being present, deliberately not on their values:
      # Noctalia rewrites them with the weather grid point it actually served, and rewriting
      # that every login would throw away the cached forecast for no gain.
      seedNoctaliaLocation = pkgs.writeShellApplication {
        name = "noctalia-seed-location";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          cache="''${XDG_CACHE_HOME:-$HOME/.cache}/noctalia"
          file="$cache/location.json"
          settings="$HOME/.config/noctalia/settings.json"
          mkdir -p "$cache"

          if [ ! -f "$file" ] \
            || [ "$(jq -r '.name // ""' "$file" 2>/dev/null)" != "${city}" ] \
            || [ -z "$(jq -r '.latitude // ""' "$file" 2>/dev/null)" ] \
            || [ -z "$(jq -r '.longitude // ""' "$file" 2>/dev/null)" ]; then
            # The five keys Noctalia's JsonAdapter declares for this file. weatherLastFetch 0
            # and a null forecast mean "fetch on the next tick", which is what a new location
            # should do.
            tmp="$(mktemp "$file.XXXXXX")"
            if jq -n --arg name "${city}" --arg lat "${latitude}" --arg lon "${longitude}" \
                 '{name: $name, latitude: $lat, longitude: $lon, weatherLastFetch: 0, weather: null}' > "$tmp"; then
              mv "$tmp" "$file"
            else
              rm -f "$tmp"
            fi
          fi

          # The settings copy of the city has to move in the SAME breath as the cache, and
          # before the shell reads either. Noctalia compares the two at startup and treats a
          # disagreement as its cue to geocode, so seeding coordinates under a settings file
          # still naming the old city would send exactly the request this module exists to
          # avoid. Skipped when the file does not exist yet, which is a first run: the shell
          # writes it, and the post-start unit sets the city over IPC.
          if [ -f "$settings" ]; then
            if [ "$(jq -r '.location.name // ""' "$settings" 2>/dev/null)" != "${city}" ] \
              || [ "$(jq -r '.location.autoLocate // false' "$settings" 2>/dev/null)" != "false" ]; then
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --arg name "${city}" '.location.name = $name | .location.autoLocate = false' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
              else
                rm -f "$tmp"
              fi
            fi
          fi
          exit 0
        '';
      };

      # Concerns 2 and 3, both of which need the shell already running.
      setNoctaliaLocation = pkgs.writeShellApplication {
        name = "noctalia-set-location";
        runtimeInputs = [
          pkgs.noctalia-shell
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"

          # Auto-locate off (concern 3). Same idempotent merge shape as noctalia-set-nightlight:
          # wait up to 30s for Noctalia to create the file, stop early when it is already off,
          # temp-file rename for atomicity, give up quietly if the file never appears. Noctalia
          # watches settings.json and reloads, so this applies live. Done before the city is
          # pushed, so the timer that could overwrite the city is stopped first.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq -r '.location.autoLocate // false' "$settings" 2>/dev/null)" = "false" ]; then
                break
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '.location.autoLocate = false' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                break
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done

          # The city over IPC (concern 2). Retries because the shell service being "started"
          # (Type=simple) does not mean its IPC socket answers yet; `get` is the verification
          # probe, as in the wallpaper push. Gives up quietly rather than failing the session:
          # a missing location costs a weather card, nothing else.
          for _ in $(seq 1 30); do
            noctalia-shell ipc call location set "${city}" >/dev/null 2>&1 || true
            if [ "$(noctalia-shell ipc call location get 2>/dev/null)" = "${city}" ]; then
              exit 0
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      # Dropped entirely when no city is set, so the empty default leaves whatever Noctalia
      # already has, the same null handling as the wallpaper sync.
      config = lib.mkIf (onNiri && city != "") {
        systemd.user.services = {
          # Runs once the shell is up and re-runs whenever it restarts, the same shape as the
          # wallpaper, color-scheme, night-light, dock, and clock syncs.
          noctalia-location = {
            Unit = {
              Description = "Sync Noctalia location to my.desktop.niri.location (niri session)";
              PartOf = [ "noctalia-shell.service" ];
              After = [ "noctalia-shell.service" ];
              Requires = [ "noctalia-shell.service" ];
            };
            Install.WantedBy = [ "noctalia-shell.service" ];
            Service = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${setNoctaliaLocation}/bin/noctalia-set-location";
            };
          };
        }
        // lib.optionalAttrs coordinatesDeclared {
          # The mirror image of the unit above: pulled in by the shell but ordered BEFORE it,
          # because the cache this seeds is read at startup and never re-read. PartOf (rather
          # than RemainAfterExit alone) is what makes a shell restart re-run it, so a changed
          # city does not wait for a fresh login.
          noctalia-location-cache = {
            Unit = {
              Description = "Seed Noctalia location coordinates, so no geocode request is made (niri session)";
              PartOf = [ "noctalia-shell.service" ];
              Before = [ "noctalia-shell.service" ];
            };
            Install.WantedBy = [ "noctalia-shell.service" ];
            Service = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${seedNoctaliaLocation}/bin/noctalia-seed-location";
            };
          };
        };
      };
    };
}
