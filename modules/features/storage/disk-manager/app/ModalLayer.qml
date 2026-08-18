// Renders whatever sits on top of the modal stack: an explanation, command output, or a
// confirmation in front of something that changes the machine. Sized as a share of the
// window so an attribute table gets room and a one-paragraph explanation does not get a
// cathedral.
//
// Layout is anchored, not stacked in a Column: the body has to absorb whatever height the
// header and the buttons do not take, and expressing that inside a Column means writing a
// height that refers to its own parent's implicitHeight, which is a binding loop.
import QtQuick
import qs

Item {
  id: root
  visible: Modals.open

  readonly property var m: Modals.top
  readonly property bool isOutput: m && m.kind === "output"
  readonly property bool isConfirm: m && m.kind === "confirm"
  readonly property var doc: (m && m.kind === "info") ? (Docs.topics[m.topic] || {
      title: "No explanation written yet",
      body: "This surface has no help attached. Add it in app/Docs.qml."
    }) : null

  readonly property string title: doc ? doc.title : (m ? (m.title || "") : "")
  readonly property string subtitle: (m && m.subtitle) ? m.subtitle : ""
  readonly property string detail: (isConfirm && m && m.detail) ? m.detail : ""
  readonly property string body: doc ? doc.body : (m ? (m.body || "") : "")

  // Backdrop. Clicking away closes, which is the expected behavior everywhere else in the
  // desktop.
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
    id: panel
    anchors.centerIn: parent
    width: Math.min(parent.width - Theme.pad * 6, root.isOutput ? 1000 : 620)
    // Output fills most of the window because an attribute table is long. Prose hugs its
    // content, with
    // a floor so a one-line explanation is still a dialog and not a sliver.
    height: root.isOutput ? Math.min(parent.height - Theme.pad * 4, parent.height * 0.86) : Math.min(parent.height - Theme.pad * 4, Math.max(180, header.implicitHeight + bodyText.implicitHeight + footer.implicitHeight + Theme.pad * 2 + Theme.padS * 3))
    radius: Theme.radius
    color: Theme.card
    border.color: root.isConfirm && root.m && root.m.danger ? Theme.error : Theme.outline
    border.width: 1

    // Swallow clicks so they do not reach the backdrop underneath.
    MouseArea {
      anchors.fill: parent
    }

    Column {
      id: header
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: Theme.pad
      spacing: 3

      Text {
        width: parent.width
        text: root.title
        color: Theme.text
        font.pointSize: Theme.fontL
        font.bold: true
        wrapMode: Text.WordWrap
      }
      Text {
        width: parent.width
        visible: root.subtitle !== ""
        text: root.subtitle
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.WordWrap
      }
    }

    Column {
      id: footer
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: Theme.pad
      spacing: Theme.padS

      Text {
        width: parent.width
        visible: root.detail !== ""
        text: root.detail
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.WordWrap
      }

      Row {
        spacing: Theme.padS
        anchors.right: parent.right

        AButton {
          label: root.isConfirm ? "Cancel" : "Close"
          onClicked: Modals.pop()
        }

        AButton {
          visible: root.isConfirm
          label: root.m ? (root.m.actionLabel || "Continue") : ""
          accent: !(root.m && root.m.danger)
          danger: root.m ? root.m.danger === true : false
          onClicked: {
            var run = root.m ? root.m.run : null;
            Modals.pop();
            if (run)
              run();
          }
        }
      }
    }

    // Prose wraps; command output does not, because wrapping a SMART attribute table
    // destroys the columns that make it readable. Output therefore scrolls in both
    // directions.
    Flickable {
      id: bodyFlick
      anchors.top: header.bottom
      anchors.bottom: footer.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: Theme.pad
      anchors.topMargin: Theme.padS
      anchors.bottomMargin: Theme.padS
      clip: true
      contentWidth: root.isOutput ? bodyText.implicitWidth : width
      contentHeight: bodyText.implicitHeight
      boundsBehavior: Flickable.StopAtBounds

      Text {
        id: bodyText
        width: root.isOutput ? implicitWidth : bodyFlick.width
        text: (root.isOutput && root.m && root.m.running && root.body === "") ? "working..." : root.body
        color: Theme.text
        font.pointSize: root.isOutput ? Theme.fontS : Theme.fontM
        font.family: root.isOutput ? "monospace" : Qt.application.font.family
        wrapMode: root.isOutput ? Text.NoWrap : Text.WordWrap
        lineHeight: root.isOutput ? 1.0 : 1.25
        textFormat: Text.PlainText
      }
    }
  }
}
