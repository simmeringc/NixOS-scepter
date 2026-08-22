// The layouts rail: save what is on screen, bring back what was saved. Docked
// beside the map rather than on a page of its own so the map visibly reacts while
// a layout restores — you watch the windows land.
import QtQuick
import QtQuick.Controls
import qs

Rectangle {
  id: root

  color: Theme.bgDeep

  Column {
    anchors.fill: parent
    anchors.margins: Theme.pad
    spacing: Theme.padS

    Column {
      id: railHeader
      width: parent.width
      spacing: Theme.padS

      Row {
        spacing: Theme.padS

        Text {
          text: "Layouts"
          color: Theme.text
          font.pointSize: Theme.fontL
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }

        InfoDot {
          topic: "presets"
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Text {
        text: "Save how your windows are arranged now, and put them back later."
        color: Theme.subtext
        font.pointSize: Theme.fontS
        width: parent.width
        wrapMode: Text.Wrap
      }

      Row {
        width: parent.width
        spacing: Theme.padS

        TextField {
          id: nameField
          width: parent.width - saveBtn.width - Theme.padS
          placeholderText: "name"
          color: Theme.text
          font.pointSize: Theme.fontS
          onAccepted: saveBtn.save()
        }

        AButton {
          id: saveBtn
          accent: true
          label: "Save"
          anchors.verticalCenter: parent.verticalCenter
          enabled_: nameField.text.length > 0 && nameOk() && !Store.busy
          disabledReason: nameField.text.length === 0 ? "" : "Names are letters, digits, dots, dashes and underscores; they become filenames. \"session\" is reserved for the automatic snapshot."

          // The CLI enforces the same rule; this only saves a round trip.
          function nameOk() {
            const n = nameField.text;
            return /^[A-Za-z0-9._-]+$/.test(n) && n.charAt(0) !== "." && n !== "session";
          }

          function save() {
            if (!enabled_)
              return;
            Store.capture(nameField.text, scopeAll.checked ? "all" : "");
            nameField.text = "";
          }

          onClicked: save()
        }
      }

      CheckBox {
        id: scopeAll
        text: "every desktop, not just this one"
        font.pointSize: Theme.fontS
        contentItem: Text {
          text: scopeAll.text
          color: Theme.subtext
          font.pointSize: Theme.fontS
          leftPadding: scopeAll.indicator.width + 4
          verticalAlignment: Text.AlignVCenter
          wrapMode: Text.Wrap
        }
      }

      Row {
        width: parent.width
        spacing: 4

        Text {
          text: "Saved into the nixos repo — commit after saving"
          color: Theme.disabledText
          font.pointSize: Theme.fontS - 1
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - 16
          elide: Text.ElideRight
        }

        InfoDot {
          topic: "presets.storage"
          size: 12
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
      }
    }

    ScrollView {
      id: presetScroll
      width: parent.width
      // Fill whatever the header controls above did not use. `parent.height - y`
      // looked equivalent and is not: y is only correct after the Column has laid
      // out, so the list got a stale height on first paint.
      height: root.height - Theme.pad * 2 - railHeader.height - Theme.padS
      contentWidth: availableWidth
      clip: true

      Column {
        width: presetScroll.availableWidth
        spacing: Theme.padS

        Text {
          visible: Store.presets.length === 0
          text: Store.presetsRead ? "Nothing saved yet. Arrange, name, Save." : "reading layouts…"
          color: Theme.disabledText
          font.pointSize: Theme.fontS
          width: parent.width
          wrapMode: Text.Wrap
        }

        Repeater {
          model: Store.presets

          delegate: PresetCard {
            required property var modelData
            preset: modelData
            width: presetScroll.availableWidth
          }
        }
      }
    }
  }
}
