// display-manager: the display-state indicator. This singleton polls
// `display-manager barstate --json` (the CLI owns the policy, including the phase
// grading; this is a face) and exposes it to the bar capsule (BarWidget.qml), which
// shows one icon, the situation as a hover tooltip, and opens the app on click.
//
// No click panel, same reasoning as Airlock's plugin: the app is where actions live,
// and a second half-featured surface in front of it is one surface too many.
import QtQuick
import Quickshell.Io
import qs.Commons

Item {
  id: root
  property var pluginApi: null

  // Precomputed by the CLI: idle | streaming | attention | bad.
  property string phase: "idle"
  property var unknown: []
  property var fallback: []
  property int count: 0
  property string mode: ""
  property bool sessionActive: false

  function parseState(txt) {
    var j;
    try {
      j = JSON.parse(txt);
    } catch (e) {
      return;
    }
    if (!j || !j.phase)
      return;
    phase = j.phase;
    unknown = j.unknown || [];
    fallback = j.fallback || [];
    count = j.count || 0;
    mode = j.mode || "";
    sessionActive = j.sessionActive === true;
  }

  // Bar tooltip: the situation in a few lines.
  function summary() {
    var lines = [];
    lines.push(count + " output(s), stream " + (mode === "mirror" ? "mirrors the LG" : mode === "dedicated" ? "is the dedicated desktop" : mode));
    if (sessionActive)
      lines.push("a Moonlight session is live");
    for (var i = 0; i < unknown.length; i++)
      lines.push(unknown[i] + " is an unknown display (nobody decided about it)");
    for (var f = 0; f < fallback.length; f++)
      lines.push(fallback[f] + " sits at its no-EDID fallback (plug not seated)");
    lines.push("click to open Display Manager");
    return lines.join("\n");
  }

  Process {
    id: poller
    command: ["sh", "-c", "display-manager barstate --json"]
    stdout: StdioCollector {
      onStreamFinished: root.parseState(this.text)
    }
  }

  function refresh() {
    if (!poller.running)
      poller.running = true;
  }

  // One barstate a minute: cheap by constitution (no DDC, no drm walk), and a TV
  // powering on shows within the minute, which is what a bar dot owes. The app is
  // the place that reacts in under a second.
  Timer {
    interval: 60 * 1000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: refresh()
}
