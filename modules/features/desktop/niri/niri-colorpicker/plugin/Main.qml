// colorpicker-status: bar presence for the resident Eyedropper instance
// (niri-colorpicker.nix). Eyedropper is a single-instance GTK app: the first Caps+E of a
// session launches the process, every later pick forwards to it over D-Bus, and it then
// stays resident holding the session's color history in memory (2.2.1 persists no
// history; killing the process is losing it). This widget makes that residency visible:
// a 5s pgrep poll, an icon in the bar only while the process is alive, RSS and uptime in
// the tooltip. Click presents the app window (where the history lives); middle-click
// quits the resident instance, at the cost of the history and a GTK cold start on the
// next pick.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
  id: root
  property var pluginApi: null

  // Probe results. pid -1 means no resident instance; rss is KiB, up is seconds.
  property int pid: -1
  property int rssKb: 0
  property int upSeconds: -1

  readonly property bool alive: pid > 0
  readonly property string glyph: "color-picker"

  readonly property string detail: "Color picker running (Eyedropper) · " + Math.round(rssKb / 1024)
                                   + " MB · up " + upText(upSeconds)
                                   + "\nclick to open · middle-click to quit"

  function upText(s) {
    if (s < 0)
      return "?";
    if (s < 90 * 60)
      return Math.max(1, Math.round(s / 60)) + "m";
    if (s < 36 * 3600)
      return Math.round(s / 3600) + "h";
    return Math.round(s / 86400) + "d";
  }

  // One probe, one line out: pid|rss|etimes, empty when not running. pgrep -o (oldest
  // match) is what selects the resident instance over the transient `--pick` forwarders,
  // which live for milliseconds and can never be older. The [r] character class keeps
  // the probe's own `sh -c` cmdline from matching its own pattern. The binary's comm is
  // the truncated wrapper name, so matching is on the full cmdline (-f), where argv[0]
  // is plain `eyedropper`.
  readonly property string probeScript: `
pid=$(pgrep -o -f '(^|/)eyedroppe[r]( |$)' 2>/dev/null) || exit 0
ps -o rss=,etimes= -p "$pid" 2>/dev/null | awk -v pid="$pid" '{printf "%s|%s|%s", pid, $1, $2}'
`

  Process {
    id: probe
    running: false
    command: ["sh", "-c", root.probeScript]
    stdout: StdioCollector {
      onStreamFinished: {
        var parts = this.text.trim().split("|");
        if (parts.length === 3) {
          root.pid = parseInt(parts[0]);
          root.rssKb = parseInt(parts[1]);
          root.upSeconds = parseInt(parts[2]);
        } else {
          root.pid = -1;
          root.rssKb = 0;
          root.upSeconds = -1;
        }
      }
    }
  }

  Timer {
    interval: 5000
    repeat: true
    running: true
    onTriggered: probe.running = true
  }

  Component.onCompleted: probe.running = true

  // Bare `eyedropper` presents the resident instance's window via the same D-Bus
  // single-instance forwarding the --pick flag uses.
  Process {
    id: opener
    running: false
    command: ["eyedropper"]
  }

  function openApp() {
    opener.running = true;
  }

  // Plain SIGTERM; GTK shuts the instance down cleanly. The command binding re-evaluates
  // from the current pid, and quit() re-probes immediately so the icon leaves the bar on
  // the next poll cycle rather than lingering up to 5s.
  Process {
    id: quitter
    running: false
    command: ["sh", "-c", "kill " + root.pid]
  }

  function quitApp() {
    if (!alive)
      return;
    quitter.running = true;
    probe.running = true;
  }
}
