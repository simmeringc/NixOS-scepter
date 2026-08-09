// airlock: the update-pipeline review surface (update security plan Part 2, U4).
// This singleton polls `airlock status --json` (the CLI owns the pipeline; this is a
// face, not a brain) and exposes the overall state to the bar capsule (BarWidget.qml).
// The click panel lists each candidate with its quarantine clock and verdicts, plus
// the three actions that matter: Run updates (spawn `airlock pull` now), Open report,
// and Apply. Report and Apply open in a terminal on purpose: apply is the deliberate
// inner door with its own confirmations and a sudo switch at the end, and the report
// deserves a pager, not a popup. All gating (quarantine clock, expedite confirmation,
// merge-cleanliness) stays in the CLI; the Apply button being disabled is a courtesy,
// not the enforcement.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Widgets

Item {
  id: root
  property var pluginApi: null

  // Overall pipeline state from the CLI: idle | aging | ready | attention | expedite.
  // "pulling" is layered on locally while a GUI-triggered pull runs.
  property string pipelineState: "idle"
  property var candidates: []
  property int firmware: 0
  readonly property bool pulling: pullProc.running
  readonly property string phase: pulling ? "pulling" : pipelineState

  // Click-panel open state, toggled by the bar widget.
  property bool panelOpen: false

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
    if (pulling)
      return "airlock pull running…";
    if (candidates.length === 0)
      return "no candidates waiting\nclick for actions";
    var lines = [];
    for (var i = 0; i < candidates.length; i++)
      lines.push(candidateLine(candidates[i]));
    if (firmware > 0)
      lines.push(firmware + " firmware update(s): airlock firmware-apply");
    lines.push("click for actions");
    return lines.join("\n");
  }

  Process {
    id: poller
    command: ["sh", "-c", "airlock status --json"]
    stdout: StdioCollector {
      onStreamFinished: root.parseStatus(this.text)
    }
  }

  function refresh() {
    if (!poller.running)
      poller.running = true;
  }

  // Slow poll: the clock moves in days, and pull/apply refresh explicitly.
  Timer {
    interval: 30 * 60 * 1000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: refresh()

  // Run updates now: starts the same systemd unit the weekly timer runs, instead of
  // spawning the pull as a shell child. The unit carries Nice=19 + idle IO (a raw
  // child ran at full priority and measurably stalled niri's input loop: "event
  // processing lagging behind" in the journal, 08-09), and the pull survives a
  // Noctalia restart. Type=oneshot makes `systemctl start` block until the pull
  // finishes, so the "pulling" indicator stays honest for the duration; the CLI
  // raises a desktop notification when the candidate lands.
  Process {
    id: pullProc
    running: false
    command: ["systemctl", "--user", "start", "airlock-pull.service"]
    onRunningChanged: {
      if (!running)
        root.refresh();
    }
  }

  function runUpdates() {
    if (!pullProc.running)
      pullProc.running = true;
  }

  // Deep reading opens the full report in a terminal pager (the plan's "opens in the
  // editor" moment; ghostty is the house terminal).
  Process {
    id: reportProc
    running: false
    command: ["ghostty", "-e", "sh", "-c", "airlock report | ${PAGER:-less}"]
  }

  function openReport() {
    if (!reportProc.running)
      reportProc.running = true;
  }

  // Apply in a terminal: the CLI's own prompts (rescan delta, expedite confirmation)
  // and the sudo switch need a real tty. Kept open at the end so the outcome is read,
  // not lost with the window. The command is built per click: the newest READY
  // candidate is applied (so an older ready one is never masked by a newer failed
  // build), and with no ready candidate but an agent expedite flag, the newest
  // candidate goes through the CLI's --expedite path, which still shows the report
  // and demands the typed confirmation in the terminal.
  Process {
    id: applyProc
    running: false
    command: []
    onRunningChanged: {
      if (!running)
        root.refresh();
    }
  }

  readonly property bool anyReady: candidates.some(c => c.state === "ready")

  function applyTarget() {
    for (var i = candidates.length - 1; i >= 0; i--)
      if (candidates[i].state === "ready")
        return {
          "date": candidates[i].date,
          "expedite": false
        };
    if (pipelineState === "expedite" && candidates.length > 0)
      return {
        "date": candidates[candidates.length - 1].date,
        "expedite": true
      };
    return null;
  }

  function applyLatest() {
    if (applyProc.running)
      return;
    var t = applyTarget();
    if (t === null)
      return;
    var cmd = "airlock apply " + t.date + (t.expedite ? " --expedite" : "");
    applyProc.command = ["ghostty", "-e", "sh", "-c", cmd + "; ec=$?; echo; printf 'airlock exited %s, press enter to close' \"$ec\"; read -r _"];
    applyProc.running = true;
  }

  // Auto-close the panel so it never sticks (it takes no keyboard focus).
  Timer {
    id: panelTimer
    interval: 20000
    repeat: false
    onTriggered: root.panelOpen = false
  }
  onPanelOpenChanged: {
    if (panelOpen) {
      refresh();
      panelTimer.restart();
    } else {
      panelTimer.stop();
    }
  }

  // The review panel: candidates with clocks and verdicts, then the action rows.
  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      required property ShellScreen modelData

      screen: modelData
      visible: root.panelOpen
      color: "transparent"

      anchors.top: true
      margins.top: Style.marginM
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      WlrLayershell.namespace: "airlock-panel"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      implicitWidth: card.implicitWidth
      implicitHeight: card.implicitHeight

      Rectangle {
        id: card
        implicitWidth: Math.max(340, col.implicitWidth + Style.margin2M * 2)
        implicitHeight: col.implicitHeight + Style.margin2M * 2
        radius: Style.radiusL
        color: Color.mSurface
        border.color: root.phase === "attention" || root.phase === "expedite" ? Color.mError : Color.mOutline
        border.width: 1

        Column {
          id: col
          anchors.centerIn: parent
          spacing: Style.marginS

          NText {
            text: "Airlock"
            pointSize: Style.fontSizeM
            color: Color.mOnSurface
          }

          NText {
            visible: root.candidates.length === 0
            text: root.pulling ? "pull running…" : "no candidates waiting"
            color: Color.mOnSurfaceVariant
          }

          Repeater {
            model: root.candidates
            delegate: NText {
              required property var modelData
              text: root.candidateLine(modelData)
              color: modelData.state === "attention" ? Color.mError : Color.mOnSurface
            }
          }

          NText {
            visible: root.firmware > 0
            text: root.firmware + " firmware update(s) · separate door: airlock firmware-apply"
            color: Color.mOnSurfaceVariant
          }

          // Action rows. Enablement is a courtesy; the CLI enforces every gate.
          Repeater {
            model: [
              {
                label: root.pulling ? "Run updates (running…)" : "Run updates now",
                enabled: !root.pulling,
                act: "pull"
              },
              {
                label: "Open report",
                enabled: root.candidates.length > 0,
                act: "report"
              },
              {
                label: root.anyReady ? "Apply ready candidate" : (root.pipelineState === "expedite" ? "Apply (expedite path)" : "Apply"),
                enabled: root.anyReady || root.pipelineState === "expedite",
                act: "apply"
              },
              {
                label: "Open console",
                enabled: true,
                act: "console"
              }
            ]
            delegate: Rectangle {
              required property var modelData
              width: col.width
              height: actionText.implicitHeight + Style.marginS * 2
              radius: Style.radiusM
              color: actionArea.containsMouse && modelData.enabled ? Color.mHover : Color.mSurfaceVariant
              opacity: modelData.enabled ? 1 : 0.4

              NText {
                id: actionText
                anchors.centerIn: parent
                text: modelData.label
                color: Color.mOnSurface
              }

              MouseArea {
                id: actionArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: modelData.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  if (!modelData.enabled)
                    return;
                  root.panelOpen = false;
                  if (modelData.act === "pull")
                    root.runUpdates();
                  else if (modelData.act === "report")
                    root.openReport();
                  else if (modelData.act === "console")
                    // The full suite window (its own quickshell instance; see
                    // airlock/console/). Detached: it outlives a shell restart.
                    Quickshell.execDetached(["airlock", "gui"]);
                  else
                    root.applyLatest();
                }
              }
            }
          }
        }
      }
    }
  }
}
