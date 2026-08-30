// Microphone: the sources, who is listening to them right now, and the dictation
// stack. Capture state reuses privacy-status - the same collector behind the bar's
// privacy dot, so this page and that dot can never disagree (Docs: mic.capture).
// The voxtype surface is its three user units, the daemon's own status (model,
// device, backend), and its TUI configurator (Docs: mic.voxtype).
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var a: DeviceStore.overview.audio || {}
  readonly property var m: DeviceStore.overview.mic || {}
  readonly property var cap: (page.m.capture || {}).mic || {}
  readonly property var daemon: (DeviceStore.overview.dictation || {}).daemon || null

  // The daemon detail is the expensive read (the voxtype CLI spawns dozens of its
  // own processes); on-open only, like the Brightness page's DDC.
  Component.onCompleted: DeviceStore.refreshDictation()

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Microphone"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "Who is listening"
      dotState: page.cap.active === true ? "warn" : (page.m.available ? "ok" : "off")
      info: "mic.capture"
      width: parent.width

      KVRow {
        k: "Capturing now"
        v: page.cap.active === undefined ? "not collected" : (page.cap.active ? ((page.cap.apps || []).join(", ") || "yes (app unnamed)") : "nothing")
        vColor: page.cap.active ? Theme.warn : Theme.good
      }
      Text {
        width: parent.width
        text: "Read from the same collector as the bar's privacy dot. Amber is awareness, not alarm: something you started is probably supposed to be listening."
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }
    }

    Repeater {
      model: page.a.sources || []
      delegate: Card {
        id: card
        required property var modelData
        width: parent.width
        title: modelData.name
        dotState: modelData.default ? "ok" : "off"
        info: "sound.wpctl"

        KVRow {
          k: "Role"
          v: card.modelData.default ? "default source (apps record from here)" : "available"
        }

        Row {
          spacing: Theme.pad
          width: parent.width

          Text {
            text: "Level"
            color: Theme.subtext
            font.pointSize: Theme.fontM
            width: Theme.labelWidth
            anchors.verticalCenter: parent.verticalCenter
          }

          Rectangle {
            width: 220
            height: 10
            radius: 5
            color: Theme.bgDeep
            border.color: Theme.outline
            border.width: 1
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
              width: Math.max(4, parent.width * Math.min(1, card.modelData.volume || 0))
              height: parent.height
              radius: 5
              color: card.modelData.muted ? Theme.off : Theme.accent
            }
          }

          Text {
            text: Math.round((card.modelData.volume || 0) * 100) + "%" + (card.modelData.muted ? " (muted)" : "")
            color: card.modelData.muted ? Theme.subtext : Theme.text
            font.pointSize: Theme.fontM
            font.family: "monospace"
            anchors.verticalCenter: parent.verticalCenter
          }

          Row {
            spacing: 4
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
              model: [-10, -5, 5, 10]
              delegate: AButton {
                required property var modelData
                readonly property int target: Math.round((card.modelData.volume || 0) * 100) + modelData
                label: (modelData > 0 ? "+" : "") + modelData
                enabled_: target >= 0 && target <= 100
                disabledReason: target > 100 ? "Capped at 100% here." : "Already at zero."
                onClicked: DeviceStore.setMicVolume(target, card.modelData.id)
              }
            }
          }
        }

        Row {
          spacing: Theme.padS
          topPadding: 2

          AButton {
            label: card.modelData.muted ? "Unmute" : "Mute"
            onClicked: DeviceStore.muteMic(card.modelData.id)
          }
          AButton {
            visible: !card.modelData.default
            label: "Make default"
            accent: true
            onClicked: DeviceStore.defaultSource(card.modelData.id)
          }
        }
      }
    }

    Card {
      title: "Dictation (voxtype)"
      dotState: {
        var vu = page.m.voxtypeUnits || [];
        if (vu.length === 0)
          return "off";
        return vu.some(u => u.active !== "active") ? "warn" : "ok";
      }
      info: "mic.voxtype"
      width: parent.width

      Repeater {
        model: page.m.voxtypeUnits || []
        delegate: KVRow {
          required property var modelData
          k: modelData.unit.replace(".service", "")
          v: modelData.active + " / " + modelData.sub
          vColor: modelData.active === "active" ? Theme.good : Theme.warn
        }
      }
      KVRow {
        visible: page.daemon !== null
        k: "Daemon"
        v: page.daemon ? ((page.daemon.class || "?") + " · model " + (page.daemon.model || "?") + " · device " + (page.daemon.device || "?")) : ""
        mono: true
      }
      Text {
        visible: (page.m.voxtypeUnits || []).length === 0
        text: "No voxtype units on this machine."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }

      Row {
        spacing: Theme.padS
        topPadding: Theme.padS
        visible: (page.m.voxtypeUnits || []).length > 0

        AButton {
          label: "Restart stack"
          onClicked: Modals.confirm({
            title: "Restart the voxtype stack",
            body: "Restarts the daemon, the hold-to-talk watcher, and audio ducking. A recording in flight is lost.",
            actionLabel: "Restart",
            run: function () {
              DeviceStore.voxtypeRestart();
            }
          })
        }
        AButton {
          label: "Configure (TUI)"
          onClicked: DeviceStore.voxtypeConfig()
        }
      }
    }
  }
}
