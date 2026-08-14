# Pin the order of the Noctalia bar's right cluster, reading left to right:
#
#   ... | NotificationHistory | Volume | Brightness | ControlCenter | SystemMonitor | Clock
#
# Read from the clock backwards, that is the statistics tile beside the date, the control
# centre beside that, then display, then volume, then notification history. SystemMonitor
# is the CPU/memory tile; Brightness is the display control.
#
# Only the TAIL is declared. Everything to the left of NotificationHistory keeps whatever
# order it has, which is what lets this coexist with the widget modules that place
# themselves and would otherwise fight a whole-cluster declaration: the privacy dot
# (security/privacy-indicator/), the backup status and desktops widgets (desktop/niri/),
# airlock (security/airlock/), and the keybind cheatsheet each prepend only themselves, and
# the media widget (niri-media.nix) and tray (niri-tray.nix) anchor only themselves beside
# their left-hand neighbour. None of them is in the run below.
#
# Widget PLACEMENT is app-managed everywhere else in this repo — niri-clock.nix declares
# the Clock's settings and deliberately declines to create or move the widget. This module
# is the exception, scoped to one run of six, because an ORDER is exactly the thing a UI
# drag reshuffles and nothing else records. Each widget's own settings object is carried
# across untouched (the clock's format, the monitor's metric toggles, volume's
# middle-click command), so this reorders and never rewrites. A widget that is missing
# entirely is created as a bare id: the run is declared, so all six exist after this runs.
#
# Same jq-merge contract as the dock, night light, and clock (README.md §6.3): wait for
# Noctalia to create the file, exit early when already correct, write through a temp file
# for atomicity, give up quietly if it never appears. Ordered after the other services
# that write bar.widgets so the tail settles last and their right[0] pins still hold.
#
# The repo wins on every login: change the order here, not by dragging widgets in
# Noctalia's Bar settings, because a UI edit is reasserted at the next login. Gated on the
# niri desktop; the osConfig read uses an `or` default for the standalone Home Manager
# path (README.md §5.4).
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

      # Left to right. The last entry is the rightmost widget on the bar.
      rightTail = [
        "NotificationHistory"
        "Volume"
        "Brightness"
        "ControlCenter"
        "SystemMonitor"
        "Clock"
      ];

      setNoctaliaBarOrder = pkgs.writeShellApplication {
        name = "noctalia-set-bar-order";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          order='${builtins.toJSON rightTail}'

          # Both jq programs are written inline rather than held in shell variables: a
          # single-quoted string containing $order trips shellcheck's SC2016 when it is
          # assigned, and writeShellApplication treats that as a build failure. As a jq
          # argument it is understood as jq's own syntax and passes, which is also the
          # shape the dock and clock syncs use.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              # Correct means: the run sits at the very END of the right cluster, in this
              # order, and appears nowhere else. Checking the tail slice rather than the
              # relative order matters — a stray widget dragged into the middle of the run
              # keeps the relative order intact and still has to be fixed.
              if [ "$(jq --argjson order "$order" -r '
                     ([.bar.widgets.right[]? | .id]) as $r
                     | ($order | length) as $k
                     | ($r | length) as $n
                     | ($n >= $k)
                       and ($r[($n - $k):] == $order)
                       and ([.bar.widgets.left[]?, .bar.widgets.center[]?]
                              | map(select(.id as $i | ($order | index($i)) != null)) | length == 0)
                       and ([.bar.widgets.right[]?]
                              | map(select(.id as $i | ($order | index($i)) != null)) | length == $k)
                   ' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              # Lift each declared widget out of whichever cluster holds it, keeping its
              # settings object, drop every copy, then append the run in order. The
              # `.id as $i` dance is not decoration — inside `$order | index(...)` the
              # input is $order, so a bare `.id` would read the id off the array and fail.
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson order "$order" '
                   def strip($o): map(select(.id as $i | ($o | index($i)) == null));
                   ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]) as $all
                   | ($order | map(. as $id | (($all | map(select(.id == $id)))[0] // {"id": $id}))) as $tail
                   | .bar.widgets.left   = ((.bar.widgets.left   // []) | strip($order))
                   | .bar.widgets.center = ((.bar.widgets.center // []) | strip($order))
                   | .bar.widgets.right  = (((.bar.widgets.right // []) | strip($order)) + $tail)
                 ' "$settings" > "$tmp" 2>/dev/null; then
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
        systemd.user.services.noctalia-bar-order = {
          Unit = {
            Description = "Pin the Noctalia bar's right-cluster order (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
            # After every other service that writes bar.widgets, so this lands last and
            # their right[0] pins survive. Ordering deps on units that are absent in a
            # given configuration are ignored by systemd, so this stays valid if one of
            # the widgets is switched off.
            After = [
              "noctalia-shell.service"
              "noctalia-privacy-indicator.service"
              "noctalia-backup-status.service"
              "noctalia-airlock.service"
              "noctalia-niri-desktops.service"
              "noctalia-cheatsheet.service"
              "noctalia-media.service"
              "noctalia-tray.service"
            ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaBarOrder}/bin/noctalia-set-bar-order";
          };
        };
      };
    };
}
