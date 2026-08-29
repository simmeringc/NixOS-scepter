// The System Settings mark: a gear. A ring with eight teeth around it, drawn from
// rectangles for the same reason InfoDot is: at sidebar size a font renders whatever
// it likes, and rectangles land where they are told. Deliberately unlike the marks of
// the absorbed apps — one gear says "settings" before a single label is read, and
// nothing else in the sidebar competes with it now that there is one window.
import QtQuick
import qs

Item {
  id: root
  property int size: 16
  implicitWidth: size
  implicitHeight: size

  // Teeth first, ring second, so the ring's stroke paints over their inner ends and
  // the joins stay clean at any size.
  Repeater {
    model: 8

    delegate: Rectangle {
      id: tooth
      required property int index
      width: root.size * 0.16
      height: root.size * 0.20
      radius: width * 0.35
      color: Theme.accent
      x: (root.size - width) / 2
      y: 0
      // Rotate each tooth around the mark's center, not its own, so eight copies of
      // the one shape become the gear.
      transform: Rotation {
        origin.x: tooth.width / 2
        origin.y: root.size / 2
        angle: tooth.index * 45
      }
    }
  }

  Rectangle {
    width: root.size * 0.68
    height: width
    radius: width / 2
    anchors.centerIn: parent
    color: "transparent"
    border.color: Theme.accent
    border.width: Math.max(1.3, root.size * 0.11)
  }
}
