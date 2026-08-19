// Sound: every PipeWire sink, through wpctl (Docs: sound.wpctl). Steppers rather
// than a live slider, same reasoning as Brightness: a drag would fire a wpctl call
// per pixel of travel. The deep end - profiles, ports, per-stream routing, boosting
// past 100% - is pavucontrol's job, launched, never absorbed (Docs: sound.mixer).
import QtQuick
import qs

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var a: Store.overview.audio || {}

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Sound"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "No audio"
      visible: page.a.available === false
      dotState: "bad"
      width: parent.width
      Text {
        width: parent.width
        text: "wpctl did not answer: " + (page.a.reason || "unknown") + ". If PipeWire is down, the whole session's audio is down, not just this page."
        color: Theme.error
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }

    Repeater {
      model: page.a.sinks || []
      delegate: Card {
        id: card
        required property var modelData
        width: parent.width
        title: modelData.name
        dotState: modelData.default ? "ok" : "off"
        info: "sound.wpctl"

        KVRow {
          k: "Role"
          v: card.modelData.default ? "default sink (everything plays here)" : "available"
        }

        Row {
          spacing: Theme.pad
          width: parent.width

          Text {
            text: "Volume"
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
                disabledReason: target > 100 ? "Capped at 100% here; louder lives in the mixer, which shows the headroom." : "Already at zero."
                onClicked: Store.setVolume(target, card.modelData.id)
              }
            }
          }
        }

        Row {
          spacing: Theme.padS
          topPadding: 2

          AButton {
            label: card.modelData.muted ? "Unmute" : "Mute"
            onClicked: Store.muteSink(card.modelData.id)
          }
          AButton {
            visible: !card.modelData.default
            label: "Make default"
            accent: true
            onClicked: Store.defaultSink(card.modelData.id)
          }
        }
      }
    }

    Card {
      title: "Mixer (pavucontrol)"
      info: "sound.mixer"
      width: parent.width
      Row {
        spacing: Theme.pad
        AButton {
          label: "Open mixer"
          onClicked: Store.mixer()
        }
        Text {
          width: Math.min(parent.parent.width - 160, Theme.measure - 160)
          text: "Per-application streams, ports, profiles, and anything above 100% live in the canonical PipeWire mixer."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.Wrap
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }
  }
}
