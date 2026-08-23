// The Security Manager mark: a shield with a sealed latch across it.
//
// The first attempt was a literal pressure hatch, a ring with bolts and an inner
// wheel. Concentric circles at 22 pixels do not read as a hatch; they read as a
// target at best and worse at worst, and the user said so. A shield is unambiguous at
// sidebar size, says "security" before you have read a single label, and the
// latch bar keeps the sealed-door idea the name is about.
//
// Drawn as a vector path rather than shipped as an asset, so it inherits the live
// Noctalia accent color and stays crisp at any size.
import QtQuick
import QtQuick.Shapes
import qs

Item {
  id: root
  property int size: 22
  property color tint: Theme.accent

  implicitWidth: size
  implicitHeight: size

  // The path is authored in a 24 unit box and scaled to whatever size is asked for,
  // which keeps the geometry readable here and the stroke proportional there.
  Shape {
    width: 24
    height: 24
    scale: root.size / 24
    transformOrigin: Item.TopLeft
    preferredRendererType: Shape.CurveRenderer
    antialiasing: true

    ShapePath {
      strokeColor: root.tint
      strokeWidth: 2
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin
      PathSvg {
        path: "M12 2.2 L20.2 5.6 V12.1 C20.2 16.7 16.8 20.4 12 21.8 C7.2 20.4 3.8 16.7 3.8 12.1 V5.6 Z"
      }
    }

    // A check, not a bar. A horizontal stroke across a shield reads as a minus sign,
    // which says "disabled" rather than "verified", and verifying is exactly what
    // this thing does before anything is allowed through.
    ShapePath {
      strokeColor: root.tint
      strokeWidth: 2.1
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin
      PathSvg {
        path: "M8.3 12.2 L11 14.9 L15.9 9.6"
      }
    }
  }
}
