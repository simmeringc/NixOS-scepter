// Bluetooth: the BlueZ adapter and its devices, through bluetoothctl. Power,
// connect and disconnect live here; pairing and everything deeper is
// blueman-manager's job, launched, never absorbed (Docs: bluetooth.blueman).
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var bt: DeviceStore.overview.bluetooth || {}
  readonly property var adapter: page.bt.adapter || null

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Bluetooth"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "Adapter (BlueZ)" + (page.adapter ? "  ·  " + page.adapter.address : "")
      dotState: DeviceStore.health("bluetooth")
      info: "bluetooth.power"
      width: parent.width

      KVRow {
        k: "State"
        v: page.bt.available === undefined ? "not collected" : (page.adapter === null ? "no adapter found" : (page.adapter.powered ? "powered" : "off (deliberate posture, not a fault)"))
      }
      KVRow {
        visible: page.adapter !== null
        k: "Visibility"
        v: page.adapter ? ((page.adapter.discoverable ? "discoverable" : "not discoverable") + ", " + (page.adapter.pairable ? "pairable" : "not pairable")) : ""
      }

      Row {
        spacing: Theme.padS
        topPadding: Theme.padS
        visible: page.adapter !== null

        AButton {
          label: page.adapter && page.adapter.powered ? "Power off" : "Power on"
          onClicked: {
            var turningOff = page.adapter && page.adapter.powered;
            Modals.confirm({
              title: turningOff ? "Power the radio off" : "Power the radio on",
              body: turningOff ? "Every connected Bluetooth device drops. The mouse survives if it is on its receiver, not on Bluetooth." : "The adapter comes up; paired devices reconnect on their own schedule.",
              actionLabel: turningOff ? "Power off" : "Power on",
              danger: turningOff,
              run: function () {
                DeviceStore.btPower(turningOff ? "off" : "on");
              }
            });
          }
        }
        AButton {
          label: "Open blueman"
          onClicked: DeviceStore.btGui()
        }
      }
    }

    Repeater {
      model: page.bt.devices || []
      delegate: Card {
        id: card
        required property var modelData
        width: parent.width
        title: modelData.name + (modelData.icon ? "  (" + modelData.icon + ")" : "")
        dotState: modelData.connected ? "ok" : "off"
        info: "bluetooth.blueman"

        KVRow {
          k: "Address"
          v: card.modelData.mac
          mono: true
        }
        KVRow {
          k: "State"
          v: (card.modelData.connected ? "connected" : "not connected") + (card.modelData.paired ? ", paired" : "") + (card.modelData.trusted ? ", trusted" : "")
          vColor: card.modelData.connected ? Theme.good : Theme.text
        }
        KVRow {
          visible: card.modelData.battery !== null && card.modelData.battery !== undefined
          k: "Battery"
          v: (card.modelData.battery || 0) + "%"
        }

        Row {
          spacing: Theme.padS
          topPadding: 2

          AButton {
            visible: !card.modelData.connected
            label: "Connect"
            accent: true
            enabled_: page.adapter !== null && page.adapter.powered
            disabledReason: "The adapter is off; power it on first."
            onClicked: DeviceStore.btConnect(card.modelData.mac)
          }
          AButton {
            visible: card.modelData.connected
            label: "Disconnect"
            onClicked: DeviceStore.btDisconnect(card.modelData.mac)
          }
        }
      }
    }

    Card {
      title: "No devices"
      visible: page.bt.available === true && (page.bt.devices || []).length === 0 && page.adapter !== null
      width: parent.width
      Text {
        width: parent.width
        text: "Nothing paired. Pairing lives in blueman-manager (the button above): scan, pair, trust there, and the device appears here."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }
  }
}
