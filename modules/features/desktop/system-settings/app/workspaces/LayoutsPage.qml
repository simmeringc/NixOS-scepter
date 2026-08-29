// Saved layouts: save what is on screen, bring back what was saved. A page like
// any other; the header stats and the sidebar's gold dot keep reporting while a
// restore rearranges the session.
import QtQuick
import QtQuick.Controls
import qs
import qs.workspaces

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  Column {
    id: col
    // Cards read badly stretched across a wide pane; the suite's measure rule,
    // applied to the page.
    width: Math.min(560, page.width)
    spacing: Theme.padS

    Row {
      spacing: Theme.padS

      Text {
        text: "Layouts"
        color: Theme.text
        font.pointSize: Theme.fontXL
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
      width: col.width
      wrapMode: Text.Wrap
    }

    Row {
      width: col.width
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
        enabled_: nameField.text.length > 0 && nameOk() && !WorkspaceStore.busy
        disabledReason: nameField.text.length === 0 ? "" : "Names are letters, digits, dots, dashes and underscores; they become filenames. \"session\" is reserved for the automatic snapshot."

        // The CLI enforces the same rule; this only saves a round trip.
        function nameOk() {
          const n = nameField.text;
          return /^[A-Za-z0-9._-]+$/.test(n) && n.charAt(0) !== "." && n !== "session";
        }

        function save() {
          if (!enabled_)
            return;
          WorkspaceStore.capture(nameField.text, scopeAll.checked ? "all" : "");
          nameField.text = "";
        }

        onClicked: save()
      }
    }

    CheckBox {
      id: scopeAll
      text: "every workspace, not just the one on screen"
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
      width: col.width
      spacing: 4

      Text {
        text: "Saved into the nixos repo — commit after saving"
        color: Theme.disabledText
        font.pointSize: Theme.fontS - 1
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        width: Math.min(implicitWidth, parent.width - 20)
      }

      InfoDot {
        topic: "presets.storage"
        size: 12
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Rectangle {
      width: col.width
      height: 1
      color: Theme.outline
    }

    Text {
      visible: WorkspaceStore.presets.length === 0
      text: WorkspaceStore.presetsRead ? "Nothing saved yet. Arrange, name, Save." : "reading layouts…"
      color: Theme.disabledText
      font.pointSize: Theme.fontS
      width: col.width
      wrapMode: Text.Wrap
    }

    Repeater {
      model: WorkspaceStore.presets

      delegate: PresetCard {
        required property var modelData
        preset: modelData
        width: col.width
      }
    }
  }
}
