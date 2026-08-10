// The information affordance: a small circled i that opens the explanation for one
// topic. Drawn rather than iconfont-loaded so it never depends on what glyphs the
// system happens to ship.
import QtQuick
import qs

Item {
  id: root
  property string topic: ""
  property int size: 15

  implicitWidth: size
  implicitHeight: size
  // Silently absent rather than dead if a page names a topic that was never written.
  visible: topic !== "" && Docs.topics[topic] !== undefined

  Rectangle {
    anchors.fill: parent
    radius: width / 2
    color: area.containsMouse ? Theme.accent : "transparent"
    border.color: area.containsMouse ? Theme.accent : Theme.subtext
    border.width: 1
    opacity: area.containsMouse ? 1 : 0.65

    Text {
      anchors.centerIn: parent
      // Optical centering: the glyph sits slightly high in its own box.
      anchors.verticalCenterOffset: 0.5
      text: "i"
      color: area.containsMouse ? Theme.onAccent : Theme.subtext
      font.pointSize: Math.round(root.size * 0.62)
      font.bold: true
      font.family: "serif"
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
