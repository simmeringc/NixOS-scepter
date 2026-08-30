// Streaming: the Sunshine triple - service, configuration, live session - plus the
// safe actions (design doc D4). Deeper configuration deliberately stays in Sunshine's
// own web UI, which this page opens but does not replace.
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var s: DeviceStore.overview.streaming || {}
  readonly property var svc: page.s.service || {}
  readonly property var sess: page.s.session || {}
  readonly property var conf: page.s.conf || {}
  readonly property var lanes: DeviceStore.overview.lanes || {}
  readonly property var capture: page.lanes.capture || null
  readonly property var duo: page.lanes.duo || ({ active: false, target: null })

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Streaming"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "Service (Sunshine)"
      dotState: DeviceStore.health("streaming")
      info: "streaming.trap"
      width: parent.width

      KVRow {
        k: "State"
        v: page.svc.ActiveState ? (page.svc.ActiveState + " / " + (page.svc.SubState || "?")) : "not collected"
        vColor: page.svc.ActiveState === "active" ? Theme.good : Theme.warn
      }
      KVRow {
        k: "Since"
        v: page.svc.ActiveEnterTimestamp || "?"
      }
      KVRow {
        k: "Restarts"
        v: page.svc.NRestarts || "0"
      }

      Row {
        spacing: Theme.padS
        topPadding: Theme.padS

        AButton {
          label: "Restart service"
          onClicked: Modals.confirm({
            title: "Restart Sunshine",
            body: "Drops any live session; the client must reconnect. This is also the fix when the tray icon was quit and the host stopped answering.",
            actionLabel: "Restart",
            run: function () {
              DeviceStore.streamRestart();
            }
          })
        }
        AButton {
          label: "Open web UI"
          onClicked: DeviceStore.webui()
        }
      }
    }

    Card {
      title: "Session"
      info: "streaming.mode"
      width: parent.width

      KVRow {
        k: "Live now"
        v: page.sess.active === undefined ? "not collected" : (page.sess.active ? ("yes, since " + (page.sess.since || "?")) : "no client connected")
        vColor: page.sess.active ? Theme.good : Theme.text
      }
      KVRow {
        visible: page.sess.encoder !== undefined && page.sess.encoder !== ""
        k: "Last encoder"
        v: page.sess.encoder || ""
        mono: true
      }
      KVRow {
        visible: (page.sess.bitrate || 0) > 0
        k: "Last bitrate"
        v: ((page.sess.bitrate || 0) / 1000000).toFixed(1) + " Mbps (the client sets this)"
      }
      KVRow {
        visible: (page.sess.monitor || "") !== ""
        k: "Captured"
        v: page.sess.monitor || ""
      }
      KVRow {
        k: "Capture errors"
        v: page.sess.captureErrors === undefined ? "?" : String(page.sess.captureErrors)
        vColor: (page.sess.captureErrors || 0) > 0 ? Theme.error : Theme.good
        info: "streaming.trap"
      }
      KVRow {
        visible: (page.sess.lastError || "") !== ""
        k: "Last error"
        v: page.sess.lastError || ""
        mono: true
        wrap: true
        vColor: Theme.error
      }
    }

    Card {
      title: "Audio"
      info: "streaming.audio"
      width: parent.width

      KVRow {
        k: "Stream lane"
        v: page.capture === null ? "no capture (Sunshine creates its stream sink per session)" : ((page.capture.target || "?") + " - a lane like any other; select it on the Sound page to send sound to the Mac")
        wrap: true
      }
      KVRow {
        visible: page.capture !== null
        k: "Isolation"
        v: page.capture && page.capture.isolated ? "capture pinned to its own sink: selecting another lane silences the Mac" : "capture is following the default sink - every lane also plays to the Mac"
        vColor: page.capture && page.capture.isolated ? Theme.good : Theme.warn
        wrap: true
      }
      KVRow {
        k: "Second lane"
        v: page.duo.active ? ("mirroring the default sink -> " + (page.duo.target || "?")) : "off (Sound page: any card's Second lane button)"
      }

      Row {
        visible: page.capture !== null && page.capture.isolated === false
        spacing: Theme.padS
        topPadding: Theme.padS
        AButton {
          label: "Repin capture"
          accent: true
          onClicked: DeviceStore.streamRepin()
        }
      }
    }

    Card {
      id: streamCard
      title: "Stream output"
      info: "streaming.mode"
      width: parent.width
      readonly property bool dp2Ready: {
        var o = DeviceStore.outputByName("DP-2");
        return o !== null && !o.fallback;
      }

      KVRow {
        k: "Configured"
        v: page.conf.output ? (page.conf.output + "  (" + (page.s.mode || "?") + ")") : "not collected"
        mono: true
      }
      KVRow {
        k: "Prep command"
        v: page.conf.prep === "set" ? "set (snaps DP-2 adjacent per session)" : "empty (mirror needs none)"
      }
      KVRow {
        k: "Encoder"
        v: page.conf.encoder || "?"
        mono: true
      }

      Row {
        spacing: Theme.padS
        topPadding: Theme.padS

        AButton {
          label: "Stream DP-3 (mirror)"
          enabled_: page.s.mode !== "mirror"
          disabledReason: "Already streaming the mirror."
          onClicked: Modals.confirm({
            title: "Flip to the DP-3 mirror",
            body: "The client sees the LG desktop, letterboxed. Restarts Sunshine and drops any live session; the CLI asks once more in its terminal.",
            actionLabel: "Flip",
            run: function () {
              DeviceStore.streamOutput("DP-3");
            }
          })
        }
        AButton {
          label: "Stream DP-2 (dedicated)"
          accent: streamCard.dp2Ready
          enabled_: page.s.mode !== "dedicated" && streamCard.dp2Ready
          disabledReason: page.s.mode === "dedicated" ? "Already streaming the dedicated desktop." : "DP-2 is at its no-EDID fallback: the dummy plug is not seated, so the Mac-shaped mode does not exist yet. This button enables itself when the plug is in."
          onClicked: Modals.confirm({
            title: "Flip to the DP-2 dedicated desktop",
            body: "The plug-day switch: the client gets the Mac-shaped 3456x2234 desktop and the LG is never touched by a session again. Restarts Sunshine; the CLI asks once more in its terminal.",
            actionLabel: "Flip",
            run: function () {
              DeviceStore.streamOutput("DP-2");
            }
          })
        }
      }
    }

    Card {
      title: "Paired clients"
      info: "streaming.paired"
      width: parent.width

      Repeater {
        model: page.s.paired || []
        delegate: KVRow {
          required property var modelData
          required property int index
          k: index === 0 ? "Clients" : ""
          v: modelData
        }
      }
      Text {
        visible: (page.s.paired || []).length === 0
        text: "None paired. Pairing happens once per client, through the web UI's PIN page (2026-08-17_pairing-runbook.md)."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }
    }
  }
}
