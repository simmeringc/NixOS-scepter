// The modal surface: a scrim over the whole window and one card for whatever sits on
// top of the stack. The kinds are the union of the five sibling layers: an explanation
// from Docs.qml (plus its inline sibling for one-off text), a single-field prompt, a
// confirmation gate, the restore-plan preview, command output in a monospace pane that
// scrolls both ways (wrapping an attribute table destroys the columns that make it
// readable), and the security candidate report, loaded from the section on demand so
// this file never depends on a section type at parse time.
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

  // The shell's keyboard Item. The prompt's TextField takes scope focus with
  // forceActiveFocus, and nothing gives it back on its own: without this hand-back
  // every key the shell owns (j/k, digits, q, Esc, Ctrl+R) stays dead after the
  // first prompt closes.
  property Item keyboardOwner: null

  readonly property var m: Modals.top
  readonly property string kind: m ? String(m.kind) : ""
  readonly property bool isOutput: kind === "output"
  readonly property bool isReport: kind === "report"
  readonly property bool isConfirm: kind === "confirm"
  // Fallback object rather than a blank pane when a topic was never written: the
  // modal itself says where the copy is missing from.
  readonly property var doc: kind === "info" ? (Docs.topics[m.topic] || {
      title: "No explanation written yet",
      body: "This surface has no help attached. Add the topic in app/Docs.qml or the owning section's Docs singleton."
    }) : null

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
    width: Math.min(root.isReport ? 1180 : root.isOutput ? 1000 : root.kind === "plan" ? 680 : 560, root.width - Theme.pad * 4)
    implicitHeight: Math.min(body.implicitHeight + Theme.pad * 2, root.height - Theme.pad * 4)
    radius: Theme.radius
    color: Theme.card
    border.color: root.isConfirm && root.m && root.m.danger ? Theme.error : Theme.outline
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

      Row {
        width: parent.width
        spacing: Theme.padS

        Text {
          width: parent.width - closeBtn.width - Theme.padS
          text: {
            if (!root.m)
              return "";
            if (root.kind === "info")
              return root.doc.title;
            if (root.kind === "plan")
              return "What restoring \"" + root.m.name + "\" would do";
            if (root.isReport)
              return "Candidate " + (root.m.date !== "" ? root.m.date : "review");
            return root.m.title || "";
          }
          color: Theme.text
          font.pointSize: Theme.fontL
          font.bold: true
          wrapMode: Text.Wrap
        }

        Rectangle {
          id: closeBtn
          width: 26
          height: 26
          radius: 13
          color: closeArea.containsMouse ? Theme.cardHi : "transparent"
          Text {
            anchors.centerIn: parent
            text: "×"
            color: Theme.subtext
            font.pointSize: Theme.fontL
          }
          MouseArea {
            id: closeArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Modals.pop()
          }
        }
      }

      Text {
        width: parent.width
        visible: root.isOutput && root.m && String(root.m.subtitle || "") !== ""
        text: root.isOutput && root.m ? String(root.m.subtitle || "") : ""
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.WordWrap
      }

      Text {
        width: parent.width
        visible: text !== ""
        text: {
          if (!root.m)
            return "";
          if (root.kind === "info")
            return root.doc.body;
          if (root.kind === "plan" || root.isOutput || root.isReport)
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
        visible: root.isConfirm && root.m && String(root.m.detail) !== ""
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

      // ---- command output -----------------------------------------------------
      // Prose wraps; command output does not. Scrolls in both directions so a wide
      // table keeps its columns.
      Flickable {
        id: outputFlick
        width: parent.width
        visible: root.isOutput
        height: visible ? Math.max(160, root.height - 300) : 0
        clip: true
        contentWidth: outputText.implicitWidth
        contentHeight: outputText.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Text {
          id: outputText
          text: root.isOutput && root.m ? ((root.m.running && (root.m.body || "") === "") ? "working..." : (root.m.body || "")) : ""
          color: Theme.text
          font.pointSize: Theme.fontS
          font.family: "monospace"
          wrapMode: Text.NoWrap
          lineHeight: 1.0
          textFormat: Text.PlainText
        }
      }

      // ---- the candidate report -----------------------------------------------
      // Loaded by filename so this file parses without the security section present;
      // ReportBody fetches for itself, so nothing here touches a section store.
      Loader {
        id: reportLoader
        width: parent.width
        visible: root.isReport
        active: root.isReport
        height: active ? Math.max(200, root.height - 300) : 0
        source: active ? "security/ReportBody.qml" : ""
        onLoaded: item.date = root.m && root.m.date !== undefined ? String(root.m.date) : ""
      }

      Text {
        width: parent.width
        visible: root.isReport && reportLoader.status === Loader.Error
        text: "Report view failed to load: security/ReportBody.qml"
        color: Theme.error
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }

      TextField {
        id: field
        visible: root.kind === "prompt"
        width: parent.width
        placeholderText: root.kind === "prompt" && root.m ? root.m.placeholder : ""
        color: Theme.text
        font.pointSize: Theme.fontM
        onAccepted: root.commit()
        // While the field holds focus the shell's key handler never sees Escape,
        // so the peel contract has to live here too.
        Keys.onEscapePressed: Modals.pop()
      }

      Item {
        width: parent.width
        height: Theme.padS
      }

      Row {
        anchors.right: parent.right
        spacing: Theme.padS

        AButton {
          visible: root.isReport
          label: "How to read this"
          onClicked: Modals.info("updates.report")
        }

        AButton {
          visible: root.isReport && root.m && root.m.openTerm !== null && root.m.openTerm !== undefined
          label: "Open in terminal"
          onClicked: {
            var fn = root.m ? root.m.openTerm : null;
            Modals.pop();
            if (fn)
              fn();
          }
        }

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
          visible: root.isConfirm
          label: root.isConfirm && root.m ? root.m.actionLabel : ""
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
    var mm = Modals.top;
    if (!mm || mm.kind !== "prompt")
      return;
    if (field.text.length === 0)
      return;
    var fn = mm.run;
    Modals.pop();
    if (fn)
      fn(field.text);
  }

  // Seed the field when a prompt opens, and clear it when the stack empties, so a
  // second prompt never inherits the previous answer.
  Connections {
    target: Modals
    function onStackChanged() {
      var mm = Modals.top;
      if (mm && mm.kind === "prompt") {
        field.text = mm.value || "";
        field.forceActiveFocus();
        field.selectAll();
      } else {
        field.text = "";
        // Whatever closed the prompt (commit, Escape, scrim click), the shell's
        // keyboard Item gets focus back; this also holds while non-prompt modals
        // sit on the stack, which is what keeps Escape peeling them.
        if (root.keyboardOwner)
          root.keyboardOwner.forceActiveFocus();
      }
    }
  }
}
