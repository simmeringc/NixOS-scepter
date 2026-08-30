// Brightness: the panel layer. DDC for the displays that answer it, which on this
// machine is the LG alone. The read happens when this page opens and after every set -
// never on a timer, because each is a real I2C transaction (Docs: brightness.ddc).
// Steppers rather than a live slider for the same reason: a slider drag would fire a bus
// write per pixel of travel.
//
// This layer is independent of the warm layer on the Color page. The two named presets
// below were measured as a pair with it, and are offered as values, not as a mode: moving
// brightness never moves the white and moving the white never moves brightness.
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var b: DeviceStore.overview.brightness || {}

  Component.onCompleted: DeviceStore.refreshDdc()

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
        readonly property var out: DeviceStore.outputByName(modelData.name)
        width: parent.width
        title: (card.out && card.out.make !== "Unknown" ? card.out.make + " " + card.out.model : modelData.name) + (modelData.bus !== null && modelData.bus !== undefined ? " (DDC bus " + modelData.bus + ")" : " (no bus)")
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
                    onClicked: DeviceStore[ctlRow.modelData.setter](ctlRow.val.value + modelData, card.modelData.name)
                  }
                }
              }
            }
          }

          // The measured pair. Values, not a mode: clicking one moves brightness and
          // nothing else (Docs: brightness.presets).
          Row {
            visible: (page.b.presets || []).length > 0
            spacing: Theme.padS
            topPadding: Theme.padS
            width: parent.width

            Text {
              text: "Measured"
              color: Theme.subtext
              font.pointSize: Theme.fontM
              width: Theme.labelWidth
              anchors.verticalCenter: parent.verticalCenter
            }

            Repeater {
              model: page.b.presets || []
              delegate: AButton {
                required property var modelData
                label: modelData.value + "  " + modelData.label
                enabled_: String((card.modelData.brightness || {}).value) !== modelData.value
                disabledReason: "Already at that value."
                onClicked: DeviceStore.setBrightness(parseInt(modelData.value), card.modelData.name)
              }
            }

            InfoDot {
              topic: "brightness.presets"
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          Repeater {
            model: page.b.presets || []
            delegate: Text {
              required property var modelData
              width: parent.width
              text: modelData.value + " → " + modelData.note
              color: Theme.subtext
              font.pointSize: Theme.fontS
              wrapMode: Text.Wrap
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

    // Bus numbers move. This card exists because they moved once already and the page
    // said the LG did not answer DDC rather than saying it had gone looking.
    Card {
      title: "Bus discovery (ddcutil detect)"
      width: parent.width
      visible: (page.b.list || []).length > 0
      info: "brightness.buses"

      Text {
        width: parent.width
        text: "The configuration names connectors; the i2c bus behind each one is discovered on first use and cached for the session. The NVIDIA driver renumbers those buses between boots, so a pinned number goes stale silently and points reads at a different monitor. A failed read triggers one rescan automatically before anything is called unsupported."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }

      AButton {
        label: "Rescan buses"
        onClicked: DeviceStore.ddcRescan()
      }

      Text {
        width: parent.width
        text: "Takes about nine seconds: detect probes every bus, including the ones that will never answer. Only displays declared to answer DDC are ever read - the TV ignores the protocol entirely and its own remote is the only brightness control it has."
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }
    }
  }
}
