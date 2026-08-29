// One fact: label on the left, value beside it, optional explanation on the label.
// The value is deliberately close to its label rather than pushed to the far edge of
// the card, and the whole row is bounded by the card's readable measure.
import QtQuick
import qs

Row {
  id: root
  property string k: ""
  property string v: ""
  property string info: ""
  property color vColor: Theme.text
  property bool mono: false
  // Long values (a store path, a list of inputs) read better wrapped than truncated.
  property bool wrap: false

  spacing: Theme.padS
  width: parent ? parent.width : implicitWidth

  Row {
    width: Theme.labelWidth
    spacing: 5
    Text {
      text: root.k
      color: Theme.subtext
      font.pointSize: Theme.fontM
      anchors.verticalCenter: parent.verticalCenter
      elide: Text.ElideRight
      width: Math.min(implicitWidth, Theme.labelWidth - (root.info !== "" ? 20 : 0))
    }
    InfoDot {
      topic: root.info
      size: 13
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  Text {
    text: root.v
    color: root.vColor
    font.pointSize: Theme.fontM
    // Not undefined for the non-mono case: QML rejects it and warns per instance.
    font.family: root.mono ? "monospace" : Qt.application.font.family
    width: Math.max(0, root.width - Theme.labelWidth - Theme.padS)
    elide: root.wrap ? Text.ElideNone : Text.ElideRight
    wrapMode: root.wrap ? Text.WordWrap : Text.NoWrap
    anchors.verticalCenter: parent.verticalCenter
  }
}
