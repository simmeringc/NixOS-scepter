// The wordmark's glyph: a platter seen from above. An outer ring, an inner ring, and the
// spindle at the center, with the outer ring accented because that is where the data
// actually lives on a disk that fills from the outside in.
//
// Drawn rather than typeset for the same reason InfoDot is: at 16 pixels a font renders
// whatever it likes, and rectangles land where they are told. Deliberately not the stacked
// slabs NixOS Manager uses - two applications in the same sidebar shape need marks that are
// distinguishable at a glance and at 13 pixels.
import QtQuick
import qs

Item {
  id: root
  property int size: 16
  implicitWidth: size
  implicitHeight: size

  readonly property real stroke: Math.max(1.3, size * 0.1)

  // Outer ring: the platter's edge.
  Rectangle {
    anchors.fill: parent
    radius: width / 2
    color: "transparent"
    border.color: Theme.accent
    border.width: root.stroke
  }

  // Inner ring: the landing zone.
  Rectangle {
    width: root.size * 0.52
    height: width
    radius: width / 2
    anchors.centerIn: parent
    color: "transparent"
    border.color: Theme.subtext
    border.width: Math.max(1, root.stroke * 0.8)
  }

  // Spindle.
  Rectangle {
    width: root.size * 0.17
    height: width
    radius: width / 2
    anchors.centerIn: parent
    color: Theme.off
  }
}
