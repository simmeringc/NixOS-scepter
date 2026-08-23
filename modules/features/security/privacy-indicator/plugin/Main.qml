// privacy-indicator: the OverSight port (endpoint security plan Part 1, Layer 4). This
// singleton polls a small backend (`privacy-status`, shipped by privacy-indicator.nix)
// that reports which applications are actively capturing the microphone, camera or
// screen, and exposes that state to the bar widget (BarWidget.qml). It also owns the
// click-detail popup.
//
// Detection lives in the backend, not here, because it is testable there: the mic signal
// is a PipeWire Stream/Input/Audio node in state "running" (the RNNoise denoise plumbing
// is filtered out), the camera signal is any process holding a /dev/video* fd open, and
// the screen signal is a portal screencast plus the direct wlr-screencopy clients the
// portal never sees. The backend emits {mic,cam,screen} each {active,apps} as JSON; this
// file just polls and renders.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Widgets

Item {
  id: root
  property var pluginApi: null

  // Live state, read by BarWidget.qml via pluginApi.mainInstance.
  property bool micActive: false
  property bool camActive: false
  property bool screenActive: false
  property var micApps: []
  property var camApps: []
  property var screenApps: []
  // "hh:mm" the current activation began (for the detail popup); "" when inactive.
  property string micSince: ""
  property string camSince: ""
  property string screenSince: ""

  readonly property bool anyActive: micActive || camActive || screenActive

  // Rows for the detail popup: [{icon, app, since}].
  property var detailModel: []

  // Click-detail popup open state, toggled by the bar widget.
  property bool detailOpen: false

  function parseStatus(txt) {
    var j;
    try {
      j = JSON.parse(txt);
    } catch (e) {
      return;
    }
    if (!j || !j.mic || !j.cam)
      return;

    // `screen` is read defensively rather than required, because the QML and the backend
    // update through different doors: home-manager relinks this plugin, but the backend
    // is a SYSTEM package, so between a shell restart and a system activation this file
    // can legitimately be newer than the privacy-status it is polling. Treating a missing
    // key as "no capture" degrades that window to the old two-signal behaviour instead of
    // bailing out of parseStatus and freezing the mic and camera dots too.
    var scr = j.screen || {
      "active": false,
      "apps": []
    };

    // Latch activation start times on the false -> true transitions.
    if (j.mic.active && !micActive)
      micSince = Qt.formatDateTime(new Date(), "hh:mm");
    if (!j.mic.active)
      micSince = "";
    if (j.cam.active && !camActive)
      camSince = Qt.formatDateTime(new Date(), "hh:mm");
    if (!j.cam.active)
      camSince = "";
    if (scr.active && !screenActive)
      screenSince = Qt.formatDateTime(new Date(), "hh:mm");
    if (!scr.active)
      screenSince = "";

    micActive = j.mic.active;
    camActive = j.cam.active;
    screenActive = scr.active;
    micApps = j.mic.apps || [];
    camApps = j.cam.apps || [];
    screenApps = scr.apps || [];

    rebuildDetail();

    // Nothing in use => nothing to show; drop the popup if it was open.
    if (!anyActive)
      detailOpen = false;
  }

  function rebuildDetail() {
    var rows = [];
    for (var i = 0; i < micApps.length; i++)
      rows.push({
        "icon": "microphone",
        "app": micApps[i],
        "since": micSince
      });
    for (var k = 0; k < camApps.length; k++)
      rows.push({
        "icon": "camera",
        "app": camApps[k],
        "since": camSince
      });
    for (var s = 0; s < screenApps.length; s++)
      rows.push({
        "icon": "cast",
        "app": screenApps[s],
        "since": screenSince
      });
    detailModel = rows;
  }

  // Poll the backend. Process resets running=false on exit; the timers restart it.
  Process {
    id: poller
    command: ["sh", "-c", "privacy-status"]
    stdout: StdioCollector {
      onStreamFinished: root.parseStatus(this.text)
    }
  }

  // Every backend run starts here, so the rate floor on the fast path below cannot be
  // sidestepped depending on which timer happened to fire.
  property double lastPollMs: 0

  function runPoll() {
    if (poller.running)
      return;
    root.lastPollMs = Date.now();
    poller.running = true;
  }

  Timer {
    interval: 2000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.runPoll()
  }

  // Event fast path (the bare 2s poll alone makes the dot trail the actual
  // capture start, visibly slower than voxtype's own waveform). A persistent pw-mon
  // fires on every PipeWire graph change, and a capture stream starting IS such a
  // change, so the mic side now reacts within the debounce plus one privacy-status
  // run (a few hundred ms). The 2s timer above stays: it is the fallback if pw-mon
  // is missing, and the ONLY signal for the camera side (direct /dev/video* opens
  // never touch the PipeWire graph). stdbuf keeps pw-mon line-buffered through the
  // pipe; the debounce collapses event bursts into a single poll.
  Process {
    id: monitor
    running: true
    command: ["sh", "-c", "exec stdbuf -oL pw-mon"]
    stdout: SplitParser {
      onRead: () => pokeTimer.restart()
    }
  }

  // Rate floor on the fast path. The debounce is trailing-edge, so it collapses a BURST
  // of events but does nothing about a STREAM, and pw-mon emits continuously for as long
  // as anything is running. Without this floor the fast path settles into one backend
  // run every 150ms; each run is seven processes, so it sustains ~45 execs a second and
  // buries the audit flight recorder, whose retention window is a process budget rather
  // than a duration (security/auditd.nix). Reacting quickly to the FIRST event after a
  // quiet period is the whole point of this path and still happens: it is only a
  // sustained stream that falls back to the 2s timer, and during one of those the
  // capture state is not changing anyway.
  readonly property int minPollGapMs: 1000

  Timer {
    id: pokeTimer
    interval: 150
    repeat: false
    onTriggered: {
      if (Date.now() - root.lastPollMs >= root.minPollGapMs)
        root.runPoll();
    }
  }

  // pw-mon should never exit; if it does (a PipeWire restart), revive it.
  Timer {
    interval: 30000
    repeat: true
    running: true
    onTriggered: {
      if (!monitor.running)
        monitor.running = true;
    }
  }

  // Auto-close the detail popup so it never sticks (no keyboard focus to dismiss it).
  Timer {
    id: detailTimer
    interval: 8000
    repeat: false
    onTriggered: root.detailOpen = false
  }
  onDetailOpenChanged: {
    if (detailOpen)
      detailTimer.restart();
    else
      detailTimer.stop();
  }

  // The click-detail popup: a small top-center panel listing each active source, the
  // program using it, and since when. Modeled on the reference plugin's toast window.
  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      required property ShellScreen modelData

      screen: modelData
      visible: root.detailOpen && root.anyActive
      color: "transparent"

      anchors.top: true
      margins.top: Style.marginM
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      WlrLayershell.namespace: "privacy-indicator-detail"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      implicitWidth: card.implicitWidth
      implicitHeight: card.implicitHeight

      Rectangle {
        id: card
        implicitWidth: Math.max(220, col.implicitWidth + Style.margin2M * 2)
        implicitHeight: col.implicitHeight + Style.margin2M * 2
        radius: Style.radiusL
        color: Color.mSurface
        border.color: Color.mError
        border.width: 1

        Column {
          id: col
          anchors.centerIn: parent
          spacing: Style.marginS

          NText {
            text: "In use"
            pointSize: Style.fontSizeM
            color: Color.mError
          }

          Repeater {
            model: root.detailModel
            delegate: Row {
              required property var modelData
              spacing: Style.marginS
              NIcon {
                icon: modelData.icon
                color: Color.mError
                pointSize: Style.fontSizeM
              }
              NText {
                text: modelData.app + (modelData.since ? "  ·  since " + modelData.since : "")
                color: Color.mOnSurface
              }
            }
          }
        }
      }
    }
  }
}
