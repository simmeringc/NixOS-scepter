# Where this machine is, as far as Noctalia is concerned. Feeds the weather card in the
# calendar panel, any weather widget, and sunrise/sunset if the color scheme is ever put on
# location scheduling. The night light does not use it: noctalia-nightlight.nix runs forced,
# which is time- and location-independent by construction.
#
# Noctalia stores a city NAME, not coordinates (Services/Location/LocationService.qml). It
# geocodes the name once through api.noctalia.dev, caches the resulting lat/lon in its own
# cache dir, and re-geocodes only when the name changes. Weather then comes from
# api.open-meteo.com every 30 minutes off those coordinates.
#
# Two settings, two mechanisms, because Noctalia only exposes one of them over IPC:
#
#   1. The city goes over IPC (`location set`), the same push-on-login shape as the wallpaper
#      and color scheme in niri-session.nix. The verb sets the name and calls the location
#      service's update(), so the geocode happens at once, and Noctalia persists the value
#      itself. Nothing here writes settings.json for this half.
#   2. Auto-locate is pinned OFF by a jq MERGE into the app-managed settings.json
#      (README.md §6.3), because no IPC verb reaches it. Auto-locate makes Noctalia GET
#      api.noctalia.dev/geolocate every 30 minutes and assign the IP-derived city back into
#      the settings, which would both beacon on a timer and silently overwrite the value
#      declared here. Pinning it is what makes the declared city authoritative rather than a
#      default. It also resolves to the wrong city behind a tailnet exit node.
#      (Upstream is inconsistent about its default: the settings adapter says false, the
#      shipped Assets/settings-default.json says true, which is why the settings panel marks
#      Auto-locate as changed-from-default. Only the adapter value is ever applied.)
#
# Order matters inside the script: pin auto-locate before pushing the city, so the timer that
# could overwrite the city is stopped first.
#
# The rest of Noctalia's `location` settings block is unrelated preference state (temperature
# unit, calendar layout, weather toggles) and stays app-managed.
#
# The repo wins on every login: set the city in the host, not in Noctalia's Settings > Region
# panel, because a UI change is reasserted at the next login. Gated on the niri desktop; the
# osConfig read uses an `or` default for the standalone Home Manager path (README.md §5.4).
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      # Declared here rather than in the desktop-neutral options.nix for the same reason as
      # my.desktop.niri.colorScheme (niri.nix): only the Noctalia session consumes it.
      # Free text because it is handed to a geocoder, not chosen from a list. The format the
      # settings panel suggests is "City, Region" ("e.g. Toronto, ON"), and the geocoder
      # needs the region to disambiguate: a bare "Boulder" can land in Wyoming.
      options.my.desktop.niri.location = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "Boulder, Colorado";
        description = "City Noctalia resolves weather and location scheduling from, pushed over IPC on each niri login and geocoded by api.noctalia.dev. Empty leaves Noctalia's location untouched.";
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
      location = osConfig.my.desktop.niri.location or "";

      setNoctaliaLocation = pkgs.writeShellApplication {
        name = "noctalia-set-location";
        runtimeInputs = [
          pkgs.noctalia-shell
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"

          # Auto-locate off (see header, concern 2). Same idempotent merge shape as
          # noctalia-set-nightlight: wait up to 30s for Noctalia to create the file, stop early
          # when it is already off, temp-file rename for atomicity, give up quietly if the file
          # never appears. Noctalia watches the file and reloads, so this applies live.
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

          # The city over IPC (see header, concern 1). Retries because the shell service being
          # "started" (Type=simple) does not mean its IPC socket answers yet; `get` is the
          # verification probe, as in the wallpaper push. Gives up quietly rather than failing
          # the session: a missing location costs a weather card, nothing else.
          for _ in $(seq 1 30); do
            noctalia-shell ipc call location set "${location}" >/dev/null 2>&1 || true
            if [ "$(noctalia-shell ipc call location get 2>/dev/null)" = "${location}" ]; then
              exit 0
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      # Dropped entirely when no city is set, so the option's empty default leaves whatever
      # Noctalia already has, the same null handling as the wallpaper sync.
      config = lib.mkIf (onNiri && location != "") {
        # Oneshot bound to noctalia-shell, the same shape as the wallpaper, color-scheme,
        # night-light, dock, and clock syncs: runs once the shell is up, re-runs whenever it
        # restarts. RemainAfterExit keeps it "active" after success.
        systemd.user.services.noctalia-location = {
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
      };
    };
}
