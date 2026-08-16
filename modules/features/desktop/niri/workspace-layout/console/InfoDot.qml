// The information affordance: a circled i that opens the explanation for one topic.
// Ported from the Airlock console, including the reason it is drawn rather than
// typeset: a text "i" centered in a small circle lands wherever the font's metrics put
// it, which is never the optical center and reads as visibly crooked next to a label.
// Two rectangles land exactly where they are told at any size.
//
// Callers must still center the dot itself in its row (anchors.verticalCenter); this
// only guarantees the glyph is centered inside the ring.
import QtQuick
import qs

Item {
  id: root
  property string topic: ""
  property int size: 15

  implicitWidth: size
  implicitHeight: size
  // Silently absent rather than dead if a call site names a topic nobody wrote.
  visible: topic !== "" && Docs.topics[topic] !== undefined

  readonly property bool hot: area.containsMouse
  readonly property color ink: hot ? Theme.onAccent : Theme.subtext
  readonly property real stroke: Math.max(1.4, size * 0.115)

  Rectangle {
    id: ring
    anchors.fill: parent
    radius: width / 2
    color: root.hot ? Theme.accent : "transparent"
    border.color: root.hot ? Theme.accent : Theme.subtext
    border.width: 1
    opacity: root.hot ? 1 : 0.7

    // Tittle.
    Rectangle {
      width: root.stroke
      height: root.stroke
      radius: width / 2
      color: root.ink
      x: (parent.width - width) / 2
      y: parent.height * 0.235
    }

    // Stem.
    Rectangle {
      width: root.stroke
      height: parent.height * 0.34
      radius: width / 2
      color: root.ink
      x: (parent.width - width) / 2
      y: parent.height * 0.44
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: Modals.info(root.topic)
  }
}
