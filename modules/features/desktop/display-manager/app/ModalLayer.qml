// Renders whatever sits on top of the modal stack: an explanation or a confirmation
// in front of something that changes the machine. Sized as a share of the window so a
// one-paragraph explanation does not get a cathedral.
import QtQuick
import qs

Item {
  id: root
  visible: Modals.open

  readonly property var m: Modals.top
  readonly property bool isConfirm: m && m.kind === "confirm"
  readonly property var doc: (m && m.kind === "info") ? (Docs.topics[m.topic] || {
      title: "No explanation written yet",
      body: "This surface has no help attached. Add it in app/Docs.qml."
    }) : null

  // Backdrop. Clicking away closes, which is the expected behavior everywhere else
  // in the desktop.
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
    width: Math.min(parent.width - 160, 640)
    height: Math.min(parent.height - 160, contentCol.implicitHeight + 40)
    radius: Theme.radius + 2
    color: Theme.card
    border.color: root.isConfirm && root.m.danger ? Theme.error : Theme.outline
    border.width: 1

    // Swallow clicks so they do not reach the backdrop.
    MouseArea {
      anchors.fill: parent
    }

    Column {
      id: contentCol
      anchors.fill: parent
      anchors.margins: Theme.pad + 4
      spacing: Theme.pad

      Row {
        width: parent.width
        spacing: Theme.padS

        Text {
          width: parent.width - closeBtn.width - Theme.padS
          text: root.isConfirm ? root.m.title : (root.doc ? root.doc.title : "")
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

      // --- explanation ---------------------------------------------------------
      Text {
        visible: root.doc !== null
        width: parent.width
        text: root.doc ? root.doc.body : ""
        color: Theme.subtext
        font.pointSize: Theme.fontM
        lineHeight: 1.35
        wrapMode: Text.Wrap
      }

      // --- confirmation --------------------------------------------------------
      Text {
        visible: root.isConfirm
        width: parent.width
        text: root.isConfirm ? root.m.body : ""
        color: Theme.text
        font.pointSize: Theme.fontM
        lineHeight: 1.35
        wrapMode: Text.Wrap
      }

      Rectangle {
        visible: root.isConfirm && root.m.detail !== ""
        width: parent.width
        height: detailText.implicitHeight + Theme.padS * 2
        radius: Theme.radius - 3
        color: Theme.bgDeep
        Text {
          id: detailText
          anchors.centerIn: parent
          width: parent.width - Theme.padS * 2
          text: root.isConfirm ? root.m.detail : ""
          color: Theme.subtext
          font.family: "monospace"
          font.pointSize: Theme.fontS
          wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }
      }

      Row {
        width: parent.width
        spacing: Theme.padS
        layoutDirection: Qt.RightToLeft

        AButton {
          label: root.isConfirm ? root.m.actionLabel : "Close"
          accent: root.isConfirm
          danger: root.isConfirm && root.m.danger
          onClicked: {
            if (root.isConfirm) {
              var fn = root.m.run;
              Modals.pop();
              if (fn)
                fn();
            } else {
              Modals.pop();
            }
          }
        }

        AButton {
          visible: root.isConfirm
          label: "Cancel"
          onClicked: Modals.pop()
        }
      }
    }
  }
}
