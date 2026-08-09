// Key-value line: label left in subtext, value right in text. The console's basic
// fact row.
import QtQuick
import qs

Row {
  property string k: ""
  property string v: ""
  property color vColor: Theme.text
  spacing: Theme.padS

  Text {
    text: k
    color: Theme.subtext
    font.pointSize: Theme.fontM
    width: 190
    elide: Text.ElideRight
  }
  Text {
    text: v
    color: vColor
    font.pointSize: Theme.fontM
    elide: Text.ElideMiddle
    width: Math.min(implicitWidth, 560)
  }
}
