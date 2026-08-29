// USB: the graduated allowlist. The mode ladder is the page's centerpiece, because it
// is the one lifecycle decision here and the one with a real way to lock yourself out.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var usb: (SecurityStore.overview || {}).usb || {}

  readonly property var modeCopy: ({
      "observe": "Blocks nothing. Rules load and match so you can confirm coverage at zero risk.",
      "block-soak": "Blocks new devices, always allows anything present at boot. Locking your keyboard out is impossible. Run it about a week.",
      "block": "Even a device present at boot must match a rule. This covers something plugged in while the machine was off."
    })

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "USB allowlist (USBGuard)"
      dotState: SecurityStore.health("usb")
      info: "usb.allowlist"

      KVRow {
        k: "Enforcement"
        v: usb.mode || "unknown"
        info: "usb.modes"
        vColor: usb.mode === "block" ? Theme.good : Theme.warn
      }
      KVRow {
        k: "Devices attached"
        v: String((usb.devices || []).length)
      }
      KVRow {
        k: "Currently blocked"
        v: String((usb.blocked || []).length)
        vColor: (usb.blocked || []).length > 0 ? Theme.error : Theme.text
      }

      Text {
        text: "Before leaving observe, regenerate the rules on the hardware you actually travel with. Otherwise you arrive somewhere with a keyboard that will not enumerate."
        color: Theme.warn
        visible: usb.mode === "observe"
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }

      Row {
        spacing: Theme.padS
        Repeater {
          model: ["observe", "block-soak", "block"]
          delegate: AButton {
            required property var modelData
            label: modelData === flick.usb.mode ? modelData + ", current" : modelData
            accent: modelData === flick.usb.mode
            enabled_: modelData !== flick.usb.mode
            disabledReason: "This is the current enforcement stage."
            onClicked: Modals.confirm({
              title: "Move USB enforcement to " + modelData,
              body: flick.modeCopy[modelData] + "\n\nAdvance one step at a time and verify your peripherals at each. This edits your host configuration and rebuilds.",
              detail: "security-manager config set usbguard.mode " + modelData,
              actionLabel: "Open the change",
              danger: modelData === "block",
              run: () => SecurityStore.term("security-manager config set usbguard.mode " + modelData)
            })
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Attached devices"
      info: "usb.devices"
      constrain: false

      Repeater {
        model: usb.devices || []
        delegate: Row {
          required property var modelData
          spacing: Theme.pad
          width: parent.width

          Text {
            text: modelData.target
            color: modelData.target === "allow" ? Theme.good : Theme.error
            font.pointSize: Theme.fontM
            width: 54
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: modelData.id
            color: Theme.subtext
            font.pointSize: Theme.fontM
            font.family: "monospace"
            width: 96
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: modelData.name && modelData.name.length > 0 ? modelData.name : "unnamed device"
            color: Theme.text
            font.pointSize: Theme.fontM
            elide: Text.ElideRight
            width: Math.max(120, parent.width - 54 - 96 - 90 - Theme.pad * 3)
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: modelData.port || ""
            color: Theme.off
            font.pointSize: Theme.fontS
            width: 80
            anchors.verticalCenter: parent.verticalCenter
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Device arrivals"
      constrain: false
      EventList {
        width: parent.width
        rows: SecurityStore.evFiltered("usb", 20)
        emptyText: "No insertions this boot."
      }
    }
  }
}
