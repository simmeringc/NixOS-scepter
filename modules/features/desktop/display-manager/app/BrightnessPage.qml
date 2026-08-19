// Brightness: DDC for the displays that answer it. The read happens when this page
// opens and after every set - never on a timer, because each is a real I2C
// transaction (Docs: brightness.ddc). Steppers rather than a live slider for the same
// reason: a slider drag would fire a bus write per pixel of travel.
import QtQuick
import qs

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var b: Store.overview.brightness || {}

  Component.onCompleted: Store.refreshDdc()

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Brightness"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "Reading over DDC"
      visible: page.b.available === undefined
      width: parent.width
      Text {
        text: "First read in flight. A DDC transaction takes a moment; this is the slow collector the design doc keeps off every timer."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }
    }

    Repeater {
      model: page.b.list || []
      delegate: Card {
        id: card
        required property var modelData
        readonly property var out: Store.outputByName(modelData.name)
        width: parent.width
        title: (card.out && card.out.make !== "Unknown" ? card.out.make + " " + card.out.model : modelData.name) + " (DDC bus " + modelData.bus + ")"
        dotState: modelData.supported ? "ok" : "off"
        info: "brightness.ddc"

        KVRow {
          visible: !card.modelData.supported
          k: "Status"
          v: "does not answer DDC (" + (card.modelData.reason || "no response") + ")"
        }

        Column {
          visible: card.modelData.supported
          width: parent.width
          spacing: Theme.padS

          // One row per control: current value as a drawn meter plus stepper
          // buttons. VCP 0x10 and 0x12 are the entire writable surface (D2).
          Repeater {
            model: card.modelData.supported ? [
              { label: "Brightness", key: "brightness", setter: "setBrightness" },
              { label: "Contrast", key: "contrast", setter: "setContrast" }
            ] : []
            delegate: Row {
              id: ctlRow
              required property var modelData
              readonly property var val: card.modelData[modelData.key] || { value: 0, max: 100 }
              spacing: Theme.pad
              width: parent.width

              Text {
                text: ctlRow.modelData.label
                color: Theme.subtext
                font.pointSize: Theme.fontM
                width: Theme.labelWidth
                anchors.verticalCenter: parent.verticalCenter
              }

              // The meter: value over max, drawn.
              Rectangle {
                width: 220
                height: 10
                radius: 5
                color: Theme.bgDeep
                border.color: Theme.outline
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                  width: Math.max(4, parent.width * ctlRow.val.value / Math.max(1, ctlRow.val.max))
                  height: parent.height
                  radius: 5
                  color: Theme.accent
                }
              }

              Text {
                text: ctlRow.val.value + " / " + ctlRow.val.max
                color: Theme.text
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
                    label: (modelData > 0 ? "+" : "") + modelData
                    enabled_: ctlRow.val.value + modelData >= 0 && ctlRow.val.value + modelData <= ctlRow.val.max
                    disabledReason: "Already at the limit."
                    onClicked: Store[ctlRow.modelData.setter](ctlRow.val.value + modelData, card.modelData.name)
                  }
                }
              }
            }
          }

          Text {
            text: "Sets are written to the panel over the video cable and read back after a beat to confirm they took."
            color: Theme.subtext
            font.pointSize: Theme.fontS
          }
        }
      }
    }

    Card {
      title: "Displays without DDC"
      width: parent.width
      visible: (page.b.list || []).length > 0
      Text {
        width: parent.width
        text: "Only displays declared to answer DDC are listed; anything else (the TV) ignores the protocol entirely and its own remote is the only brightness control it has. Probing a mute display costs seconds of I2C retries per attempt, so it is not attempted."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }
  }
}
