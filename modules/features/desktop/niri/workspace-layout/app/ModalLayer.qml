// The modal surface: a scrim over the whole window and one card for whatever sits on
// top of the stack. Two kinds, because that is all this window needs: an explanation
// from Docs.qml, and a single-field prompt for renaming.
//
// Clicking the scrim peels one layer, matching Escape. The card swallows clicks so a
// stray click inside it does not dismiss what you are reading.
import QtQuick
import QtQuick.Controls
import qs

Item {
  id: root
  anchors.fill: parent
  visible: Modals.open

  readonly property var m: Modals.top

  Rectangle {
    anchors.fill: parent
    color: "#000000"
    opacity: 0.55

    MouseArea {
      anchors.fill: parent
      onClicked: Modals.pop()
    }
  }

  Rectangle {
    id: card
    anchors.centerIn: parent
    width: Math.min(560, root.width - Theme.pad * 4)
    implicitHeight: body.implicitHeight + Theme.pad * 2
    radius: Theme.radius
    color: Theme.card
    border.color: Theme.outline
    border.width: 1

    // Swallow clicks so the scrim below does not receive them.
    MouseArea {
      anchors.fill: parent
    }

    Column {
      id: body
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Theme.pad
      spacing: Theme.padS

      Text {
        width: parent.width
        text: root.m ? (root.m.kind === "info"
                        ? (Docs.topics[root.m.topic] ? Docs.topics[root.m.topic].title : root.m.topic)
                        : root.m.title) : ""
        color: Theme.text
        font.pointSize: Theme.fontL
        font.bold: true
        wrapMode: Text.Wrap
      }

      Text {
        width: parent.width
        visible: text !== ""
        text: {
          if (!root.m)
            return "";
          if (root.m.kind === "info")
            return Docs.topics[root.m.topic] ? Docs.topics[root.m.topic].body : "";
          return root.m.body;
        }
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        lineHeight: 1.25
      }

      TextField {
        id: field
        visible: root.m && root.m.kind === "prompt"
        width: parent.width
        placeholderText: root.m && root.m.kind === "prompt" ? root.m.placeholder : ""
        color: Theme.text
        font.pointSize: Theme.fontM
        onAccepted: root.commit()
      }

      Item {
        width: parent.width
        height: Theme.padS
      }

      Row {
        anchors.right: parent.right
        spacing: Theme.padS

        Button {
          text: root.m && root.m.kind === "prompt" ? "Cancel" : "Close"
          onClicked: Modals.pop()
        }

        Button {
          visible: root.m && root.m.kind === "prompt"
          text: root.m && root.m.kind === "prompt" ? root.m.actionLabel : ""
          enabled: field.text.length > 0
          onClicked: root.commit()
        }
      }
    }
  }

  function commit() {
    var m = Modals.top;
    if (!m || m.kind !== "prompt")
      return;
    if (field.text.length === 0)
      return;
    var fn = m.run;
    Modals.pop();
    if (fn)
      fn(field.text);
  }

  // Seed the field when a prompt opens, and clear it when the stack empties, so a
  // second prompt never inherits the previous answer.
  Connections {
    target: Modals
    function onStackChanged() {
      var m = Modals.top;
      if (m && m.kind === "prompt") {
        field.text = m.value || "";
        field.forceActiveFocus();
        field.selectAll();
      } else {
        field.text = "";
      }
    }
  }
}
