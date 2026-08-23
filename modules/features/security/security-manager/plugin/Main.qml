// security-manager: the update-pipeline indicator (update security plan Part 2, U4). This
// singleton polls `security-manager status --json` (the CLI owns the pipeline; this is a face,
// not a brain) and exposes the overall state to the bar capsule (BarWidget.qml), which
// shows it as one icon, the per-candidate clocks as a hover tooltip, and opens the
// app on click.
//
// No click panel with Run-updates / Report / Apply buttons, deliberately:
// the app is the place actions live, and a second half-featured surface
// in front of it was one surface too many. Everything the panel did remains in the CLI
// (security-manager pull / report / apply) and in the app, including all the gating -
// quarantine clock, expedite confirmation, merge-cleanliness - which was always
// enforced there rather than here.
import QtQuick
import Quickshell.Io
import qs.Commons

Item {
  id: root
  property var pluginApi: null

  // Overall pipeline state from the CLI: idle | aging | ready | attention | expedite.
  property string pipelineState: "idle"
  property var candidates: []
  property int firmware: 0
  readonly property string phase: pipelineState

  function parseStatus(txt) {
    var j;
    try {
      j = JSON.parse(txt);
    } catch (e) {
      return;
    }
    if (!j || !j.state)
      return;
    pipelineState = j.state;
    candidates = j.candidates || [];
    firmware = j.firmware || 0;
  }

  function clockText(c) {
    if (c.state === "attention")
      return "build failed";
    if (c.remaining <= 0)
      return "ready";
    return Math.ceil(c.remaining / 86400) + "d left";
  }

  function candidateLine(c) {
    return c.date + "  ·  " + clockText(c) + "  ·  " + c.cves_new + " new CVE  ·  agent: " + c.agent;
  }

  // Bar tooltip: one line per candidate plus the firmware door.
  function summary() {
    if (candidates.length === 0)
      return "no candidates waiting\nclick to open Security Manager";
    var lines = [];
    for (var i = 0; i < candidates.length; i++)
      lines.push(candidateLine(candidates[i]));
    if (firmware > 0)
      lines.push(firmware + " firmware update(s): security-manager firmware-apply");
    lines.push("click to open Security Manager");
    return lines.join("\n");
  }

  Process {
    id: poller
    command: ["sh", "-c", "security-manager status --json"]
    stdout: StdioCollector {
      onStreamFinished: root.parseStatus(this.text)
    }
  }

  function refresh() {
    if (!poller.running)
      poller.running = true;
  }

  // Slow poll: the clock moves in days. Nothing here mutates the pipeline any more, so
  // this is the only thing that moves the icon.
  Timer {
    interval: 30 * 60 * 1000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: refresh()
}
