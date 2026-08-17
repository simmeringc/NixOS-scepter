// The wordmark's glyph: three stacked slabs, the top one accented. Generations are layers,
// each one complete and sitting on the ones before it, and the newest is the live one.
// Drawn rather than typeset for the same reason InfoDot is: at 16 pixels a font renders
// whatever it likes, and rectangles land where they are told.
import QtQuick
import qs

Item {
  id: root
  property int size: 16
  implicitWidth: size
  implicitHeight: size

  readonly property real slab: size * 0.19
  readonly property real gap: size * 0.135

  Rectangle {
    width: root.size * 0.62
    height: root.slab
    radius: root.slab / 2
    color: Theme.accent
    x: root.size * 0.38
    y: root.size * 0.5 - root.slab * 1.5 - root.gap
  }
  Rectangle {
    width: root.size * 0.82
    height: root.slab
    radius: root.slab / 2
    color: Theme.subtext
    x: root.size * 0.18
    y: root.size * 0.5 - root.slab * 0.5
  }
  Rectangle {
    width: root.size
    height: root.slab
    radius: root.slab / 2
    color: Theme.off
    x: 0
    y: root.size * 0.5 + root.slab * 0.5 + root.gap
  }
}
