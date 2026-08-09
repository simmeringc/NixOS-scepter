// USB: USBGuard's graduated allowlist. The mode ladder is the page's centerpiece
// because that is the one lifecycle decision here: observe (watch) -> block-soak
// (block new, allow present-at-boot) -> block (hotel-room endgame). Regenerate rules
// on the travel hardware before leaving observe (usbguard.nix header).
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  readonly property var usb: (Store.overview || {}).usb || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "USB allowlist (USBGuard)"
      dotState: Store.health("usb")

      KVRow {
        k: "Mode"
        v: usb.mode || "?"
        vColor: usb.mode === "block" ? Theme.good : Theme.warn
      }
      KVRow {
        k: "Devices present"
        v: String((usb.devices || []).length)
      }
      KVRow {
        k: "Blocked now"
        v: String((usb.blocked || []).length)
        vColor: (usb.blocked || []).length > 0 ? Theme.error : Theme.text
      }
      Text {
        text: "Advance one step at a time, verifying peripherals at each. Before leaving observe: `sudo usbguard generate-policy -P` on the travel hardware, paste into usbguard.nix."
        color: Theme.subtext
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
            label: modelData + (flick.usb.mode === modelData ? " (current)" : "")
            accent: flick.usb.mode === modelData
            enabled_: flick.usb.mode !== modelData
            onClicked: Store.term("airlock config set usbguard.mode " + modelData)
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Device table (live, from the daemon)"

      Repeater {
        model: usb.devices || []
        delegate: Row {
          required property var modelData
          spacing: Theme.pad
          Text {
            text: modelData.target
            color: modelData.target === "allow" ? Theme.good : Theme.error
            font.pointSize: Theme.fontM
            width: 50
          }
          Text {
            text: modelData.id
            color: Theme.subtext
            font.pointSize: Theme.fontM
            font.family: "monospace"
            width: 90
          }
          Text {
            text: modelData.name || "(unnamed)"
            color: Theme.text
            font.pointSize: Theme.fontM
            elide: Text.ElideRight
            width: 330
          }
          Text {
            text: modelData.port || ""
            color: Theme.subtext
            font.pointSize: Theme.fontM
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "USB events"
      EventList {
        width: parent.width
        rows: Store.evFiltered("usb", 20)
        emptyText: "no insertions this boot"
      }
    }
  }
}
