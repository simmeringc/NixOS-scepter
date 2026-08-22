// The modal surface: a scrim over the whole window and one card for whatever sits on
// top of the stack. Four kinds: an explanation from Docs.qml (plus its inline
// sibling for one-off text), a single-field prompt, a confirmation gate, and the
// restore-plan preview.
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
  readonly property string kind: m ? String(m.kind) : ""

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
    width: Math.min(root.kind === "plan" ? 680 : 560, root.width - Theme.pad * 4)
    implicitHeight: Math.min(body.implicitHeight + Theme.pad * 2, root.height - Theme.pad * 4)
    radius: Theme.radius
    color: Theme.card
    border.color: root.kind === "confirm" && root.m && root.m.danger ? Theme.error : Theme.outline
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
        text: {
          if (!root.m)
            return "";
          if (root.kind === "info")
            return Docs.topics[root.m.topic] ? Docs.topics[root.m.topic].title : root.m.topic;
          if (root.kind === "plan")
            return "What restoring \"" + root.m.name + "\" would do";
          return root.m.title;
        }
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
          if (root.kind === "info")
            return Docs.topics[root.m.topic] ? Docs.topics[root.m.topic].body : "";
          if (root.kind === "plan")
            return "";
          return root.m.body || "";
        }
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        lineHeight: 1.25
      }

      Text {
        width: parent.width
        visible: root.kind === "confirm" && root.m && String(root.m.detail) !== ""
        text: root.m && root.m.detail ? String(root.m.detail) : ""
        color: Theme.disabledText
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }

      // ---- the plan preview ---------------------------------------------------
      ScrollView {
        id: planScroll
        width: parent.width
        visible: root.kind === "plan"
        height: visible ? Math.min(planCol.implicitHeight, root.height - 220) : 0
        contentWidth: availableWidth
        clip: true

        Column {
          id: planCol
          width: planScroll.availableWidth
          spacing: Theme.padS

          Text {
            visible: root.kind === "plan" && root.m && root.m.data
            text: {
              if (root.kind !== "plan" || !root.m || !root.m.data)
                return "";
              var d = root.m.data;
              var parts = [];
              parts.push((d.place || []).length + " to move");
              parts.push((d.spawn || []).length + " to launch");
              if ((d.unmatched || []).length > 0)
                parts.push((d.unmatched || []).length + " with no way back");
              return parts.join("  ·  ") + "  ·  " + (d.total || 0) + " in the layout";
            }
            color: Theme.text
            font.pointSize: Theme.fontM
          }

          Repeater {
            model: root.kind === "plan" && root.m && root.m.data ? (root.m.data.place || []) : []

            delegate: Text {
              required property var modelData
              width: planCol.width
              text: "move  " + modelData.app + (modelData.title ? "  “" + String(modelData.title).slice(0, 44) + "”" : "") + "  →  " + modelData.to
              color: Theme.subtext
              font.pointSize: Theme.fontS
              elide: Text.ElideRight
            }
          }

          Repeater {
            model: root.kind === "plan" && root.m && root.m.data ? (root.m.data.spawn || []) : []

            delegate: Text {
              required property var modelData
              width: planCol.width
              text: "launch  " + (modelData.argv ? modelData.argv.join(" ").slice(0, 64) : modelData.app) + "  →  " + modelData.to
              color: Theme.subtext
              font.pointSize: Theme.fontS
              elide: Text.ElideRight
            }
          }

          Repeater {
            model: root.kind === "plan" && root.m && root.m.data ? (root.m.data.unmatched || []) : []

            delegate: Text {
              required property var modelData
              width: planCol.width
              text: "no launch command recorded  " + modelData.app + (modelData.title ? "  “" + String(modelData.title).slice(0, 40) + "”" : "")
              color: Theme.warn
              font.pointSize: Theme.fontS
              elide: Text.ElideRight
            }
          }

          Text {
            visible: root.kind === "plan" && root.m && root.m.data && (root.m.data.place || []).length === 0 && (root.m.data.spawn || []).length === 0
            text: "Nothing to do: everything in this layout is already in place, or nothing matches."
            color: Theme.disabledText
            font.pointSize: Theme.fontS
            width: planCol.width
            wrapMode: Text.Wrap
          }
        }
      }

      TextField {
        id: field
        visible: root.kind === "prompt"
        width: parent.width
        placeholderText: root.kind === "prompt" && root.m ? root.m.placeholder : ""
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

        AButton {
          label: root.kind === "prompt" || root.kind === "confirm" ? "Cancel" : "Close"
          onClicked: Modals.pop()
        }

        AButton {
          visible: root.kind === "prompt"
          label: root.kind === "prompt" && root.m ? root.m.actionLabel : ""
          accent: true
          enabled_: field.text.length > 0
          onClicked: root.commit()
        }

        AButton {
          visible: root.kind === "confirm"
          label: root.kind === "confirm" && root.m ? root.m.actionLabel : ""
          accent: !(root.m && root.m.danger)
          danger: root.m && root.m.danger === true
          onClicked: {
            var fn = root.m ? root.m.run : null;
            Modals.pop();
            if (fn)
              fn();
          }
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
