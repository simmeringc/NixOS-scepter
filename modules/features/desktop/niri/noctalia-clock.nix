# Pin the Noctalia bar clock's display format. Noctalia's Clock widget defaults to
# "HH:mm ddd, MMM dd" (BarWidgetRegistry.qml); this desktop wants a 12-hour clock with
# seconds and the weekday first, on both bar orientations.
#
# The format lives in the widget's own settings object inside settings.json
# (bar.widgets.<section>[] entry with id "Clock"), and the `bar` IPC target exposes only
# show/hide/position/displayMode — no verb reaches widget settings. So, like the dock
# (noctalia-dock.nix) and the night light (noctalia-nightlight.nix), the reproducible path is a jq
# MERGE into Noctalia's app-managed settings.json (README.md §6.3): preserve every other
# key, write atomically. Noctalia watches the file and applies the change live; worst case
# it lands on the next shell start.
#
# Token vocabulary is Qt's date/time format (I18n.locale.toString), not strftime:
#   ddd = Mon   MMM = Aug   dd = 10   h = 12-hour hour   mm/ss   AP = AM/PM marker.
# The AP token is what selects the 12-hour clock; drop it and h reads as 24-hour. The
# vertical format is split on spaces, one part per line, which is why the same string
# renders stacked on a vertical bar. An empty tooltipFormat means "use Noctalia's default
# tooltip", and clockColor "none" leaves the clock on the normal bar foreground rather
# than a theme accent.
#
# The repo wins on every login: change the format here, not in Noctalia's Clock Settings
# panel, because a UI edit is reasserted at the next login. Gated on the niri desktop; the
# osConfig read uses an `or` default for the standalone Home Manager path (README.md §5.4).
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

      # Every key the Clock Settings panel owns, so the whole panel is declared rather than
      # half-pinned: a stray UI toggle anywhere in it is reverted, not just the format.
      # Note the two spaces before h:mm:ss — on a vertical bar that empty part is what keeps
      # the date and the time as separate stacked groups.
      clockSettings = {
        formatHorizontal = "ddd MMM dd  h:mm:ss AP";
        formatVertical = "ddd MMM dd  h:mm:ss AP";
        tooltipFormat = ""; # empty = Noctalia's default tooltip
        useCustomFont = false;
        customFont = "";
        clockColor = "none"; # normal bar foreground, no accent tint
      };

      # Same idempotent merge shape as noctalia-set-dock: wait up to 30s for Noctalia to
      # create the file, exit early when already correct, temp-file rename for atomicity,
      # give up quietly if the file never appears. Applies to every Clock widget in every
      # bar section, so moving the clock left/center/right needs no change here. A bar with
      # no Clock widget at all counts as "nothing to do" rather than something to create:
      # widget PLACEMENT stays app-managed, only its settings are declared.
      setNoctaliaClock = pkgs.writeShellApplication {
        name = "noctalia-set-clock";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          clock='${builtins.toJSON clockSettings}'
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq --argjson clock "$clock" -r '
                     [.bar.widgets[]?[]? | select(.id == "Clock")] as $widgets
                     | if ($widgets | length) == 0 then true
                       else all($widgets[]; . as $w | $clock | to_entries | all(.[]; $w[.key] == .value))
                       end' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson clock "$clock" '
                   .bar.widgets |= map_values(map(
                     if .id == "Clock" then . + $clock else . end))' "$settings" > "$tmp" 2>/dev/null; then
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
        # Oneshot bound to noctalia-shell, the same shape as the wallpaper, color-scheme,
        # night-light, and dock syncs: runs once the shell is up, re-runs whenever it restarts.
        systemd.user.services.noctalia-clock = {
          Unit = {
            Description = "Set the Noctalia bar clock format (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaClock}/bin/noctalia-set-clock";
          };
        };
      };
    };
}
