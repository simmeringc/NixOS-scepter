# Pin the order of the Noctalia bar's right cluster tail, reading left to right:
#
#   ... | System Settings gear | Cheatsheet | Launcher
#       | NotificationHistory | Volume | Brightness | ControlCenter | SystemMonitor | Clock
#
# The gear (desktop/system-settings/) is the ONE surviving app widget: the seven
# per-app pills and the apps group that arranged them were retired when the five
# QML applications merged into the System Settings window. The gear's module enables
# its plugin and retires the old pills; this list is what creates the gear's widget
# and holds its place, immediately left of the cheatsheet. What else stays declared
# is the launcher pair: the cheatsheet opens a popup, the launcher opens everything
# else.
#
# The six after them are the stock right-side run. Read from the clock backwards: the
# statistics tile beside the date, the control center beside that, then display, then
# volume, then notification history. SystemMonitor is the CPU/memory tile; Brightness is the
# display control.
#
# Only this TAIL is declared. Nothing to the left of the gear is named here, which is what
# lets this coexist with the widget modules that place themselves and would otherwise fight
# a whole-cluster declaration: the privacy dot (security/privacy-indicator/), the media
# widget (noctalia-media.nix) and the tray (noctalia-tray.nix). None of them is in the run
# below.
#
# "Not named here" is not the same as "left alone", and it is worth being exact about which.
# The privacy dot is a POSITIONAL pinner of its own: it requires itself at right[0] and
# moves there on every login. Dragging it in Noctalia's UI is undone at the next login by
# that module, not by this one. The media widget and tray anchor only beside their
# left-hand neighbour. Everything else genuinely keeps the order it has. Battery is not in
# the run and therefore sits left, with the other read-only status widgets.
#
# Widget PLACEMENT is app-managed everywhere else in this repo — noctalia-clock.nix declares
# the Clock's settings and deliberately declines to create or move the widget. This module
# is the exception, scoped to one run of nine, because this ORDER is authored here and
# nothing else records it. Each widget's own settings object is
# carried across untouched (the clock's format, the monitor's metric toggles, volume's
# middle-click command), so this reorders and never rewrites. A widget that is missing
# entirely is created as a bare id: the run is declared, so all nine exist after this runs.
#
# Same jq-merge contract as the dock, night light, and clock: wait for
# Noctalia to create the file, exit early when already correct, write through a temp file
# for atomicity, give up quietly if it never appears. Ordered after the other services
# that write bar.widgets so the tail settles last and their right[0] pins still hold.
#
# The repo wins on every login: change the order here, not by dragging widgets in
# Noctalia's Bar settings, because a UI edit is reasserted at the next login. Gated on the
# niri workspace; the osConfig read uses an `or` default for the standalone Home Manager
# path.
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
        # The one app widget: the System Settings gear.
        "plugin:sc-system-settings"
        # The launcher pair: press one, a popup opens.
        "plugin:keybind-cheatsheet"
        "Launcher"
        # The stock system-control run.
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
              "noctalia-system-settings.service"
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
