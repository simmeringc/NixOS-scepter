// The Airlock mark: a pressure hatch. Drawn geometrically rather than shipped as an
// asset, so it inherits the live Noctalia accent colour, stays crisp at any size, and
// adds no file to load. A ring, six bolts, and an inner wheel read as a sealed door
// at 22 pixels, which is the whole idea behind the name.
import QtQuick
import qs

Item {
  id: root
  property int size: 22
  property color tint: Theme.accent

  implicitWidth: size
  implicitHeight: size

  // Hull.
  Rectangle {
    anchors.fill: parent
    radius: width / 2
    color: "transparent"
    border.width: Math.max(1.5, root.size * 0.085)
    border.color: root.tint
  }

  // Bolts around the rim, evenly spaced from the centre so nothing drifts as the
  // mark is resized.
  Repeater {
    model: 6
    delegate: Rectangle {
      required property int index
      readonly property real bolt: Math.max(1.6, root.size * 0.085)
      readonly property real ring: root.size * 0.335
      width: bolt
      height: bolt
      radius: bolt / 2
      color: root.tint
      // -90 degrees so the first bolt sits at the top rather than the right.
      x: root.width / 2 - width / 2 + Math.cos(index * Math.PI / 3 - Math.PI / 2) * ring
      y: root.height / 2 - height / 2 + Math.sin(index * Math.PI / 3 - Math.PI / 2) * ring
    }
  }

  // The wheel you turn to seal it.
  Rectangle {
    anchors.centerIn: parent
    width: root.size * 0.30
    height: width
    radius: width / 2
    color: "transparent"
    border.width: Math.max(1.2, root.size * 0.07)
    border.color: root.tint
  }
}
