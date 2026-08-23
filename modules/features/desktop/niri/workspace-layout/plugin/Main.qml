// sc-wslayout: a way into the Workspace Layout window, and the shape of the session
// behind it. The bar face of the wslayout tool, built the same way the security-manager and
// nixos-manager capsules are: the CLI owns the model, this singleton holds the last
// reading, and BarWidget.qml draws one capsule.
//
// THIS IS NOT THE MINI-MAP. An earlier cut of this plugin drew a live map of the focused
// lane on the bar and was dropped on request, for the reason workspace-layout.nix still
// gives: the layout is a thing you look at deliberately, not ambient status worth a
// permanent picture. What is here now is a door and a count, so the widget answers "is
// that window open, and roughly how big is the session" without trying to be the window
// it opens.
//
// EVERYTHING COMES FROM ONE BINARY. `wslayout barstate` emits a single tab-separated line
// and this file does no reduction of its own. A bar plugin runs inside noctalia-shell, a
// systemd user service, and privacy-indicator.nix writes down why that PATH may not be
// assumed to hold anything beyond /run/current-system/sw/bin. An earlier cut piped
// `show --json` into its own jq here and so quietly depended on jq being reachable from
// the bar. Now the only name this plugin resolves is `wslayout`.
//
// One cadence, because the whole line costs about 50ms: ten seconds, so the tooltip's
// window count can be up to ten seconds old. Nothing here is important enough to poll
// niri's IPC every second for, and the app is one click away when the exact arrangement
// matters.
import QtQuick
import Quickshell.Io

Item {
  id: root
  property var pluginApi: null

  // Last good reading, plus how many reads in a row have come back short.
  property bool probed: false
  property int desktops: 0
  property int lanes: 0
  property int windows: 0
  property int parked: 0 // lanes sitting on the DP-1 parking output, i.e. hidden desktops
  property int sets: 0 // displays carrying their own workspace set (0 until the CLI reports it)
  property int recoveryGroups: 0 // offline displays waiting in the recovery area
  property string activeDesktop: ""
  property bool appRunning: false
  property int failures: 0

  // Three states, and the middle one is the point. "unknown" is the honest reading before
  // the first line has landed and through a single hiccup; only a second consecutive
  // failure is called "down" and coloured as a fault.
  //
  // This is worth the counter. The earlier cut painted anything-but-probed in error red,
  // which meant the icon flashed red on every shell start for as long as the first probe
  // took, and again for ten seconds whenever niri was momentarily busy. A bar icon that
  // cries wolf on login is worse than one that waits ten seconds to tell the truth.
  readonly property string severity: probed ? "ok" : (failures >= 2 ? "down" : "unknown")

  function plural(n, word) {
    return n + " " + word + (n === 1 ? "" : "s");
  }

  function summary() {
    if (!probed) {
      return (failures >= 2 ? "niri is not answering IPC" : "reading the layout") + "\nclick to open Workspace Layout";
    }
    var lines = [];
    if (activeDesktop !== "")
      lines.push("on " + activeDesktop);
    var counts = plural(desktops, "desktop") + "  ·  " + plural(lanes, "lane") + "  ·  " + plural(windows, "window");
    if (sets > 1)
      counts += "  ·  " + sets + " displays";
    lines.push(counts);
    if (parked > 0)
      lines.push(plural(parked, "lane") + " off-screen");
    if (recoveryGroups > 0)
      lines.push(plural(recoveryGroups, "recovery group") + " waiting");
    lines.push(appRunning ? "window open  ·  click to raise" : "click to open Workspace Layout");
    return lines.join("\n");
  }

  // Two line shapes, accepted side by side so this out-of-store plugin and the
  // store-built CLI can deploy in either order:
  //   6 fields: running workspaces lanes windows parked activeDesktop
  //   8 fields: running workspaces lanes windows parked sets recovery activeDesktop
  // The liveness bit is first because it is the only field that survives niri not
  // answering, so a short line still tells us whether the window is open. The free-text
  // field (activeDesktop) stays last in both shapes.
  Process {
    id: probe
    running: false
    command: ["wslayout", "barstate"]
    stdout: StdioCollector {
      onStreamFinished: {
        // Strip only the trailing newline, not all whitespace: an empty workspace name is a
        // real value, and trim() would eat the tab that marks its field.
        var parts = this.text.replace(/\n$/, "").split("\t");
        if (parts.length >= 1 && (parts[0] === "0" || parts[0] === "1"))
          root.appRunning = parts[0] === "1";
        if (parts.length !== 6 && parts.length !== 8) {
          root.failures = root.failures + 1;
          if (root.failures >= 2)
            root.probed = false;
          return;
        }
        root.failures = 0;
        root.desktops = parseInt(parts[1]);
        root.lanes = parseInt(parts[2]);
        root.windows = parseInt(parts[3]);
        root.parked = parseInt(parts[4]);
        root.sets = parts.length === 8 ? parseInt(parts[5]) : 0;
        root.recoveryGroups = parts.length === 8 ? parseInt(parts[6]) : 0;
        root.activeDesktop = parts[parts.length - 1];
        root.probed = true;
      }
    }
  }

  function refresh() {
    if (!probe.running)
      probe.running = true;
  }

  Timer {
    interval: 10 * 1000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: refresh()
}
