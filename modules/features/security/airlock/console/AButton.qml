// Action button. Enablement is a courtesy; every real gate lives in the CLI the
// action spawns (same rule as the bar widget).
import QtQuick
import qs

Rectangle {
  id: root
  property string label: ""
  property bool enabled_: true
  property bool accent: false
  signal clicked

  width: t.implicitWidth + Theme.pad * 2
  height: t.implicitHeight + Theme.padS * 2
  radius: Theme.radius - 2
  color: !enabled_ ? Theme.card : accent ? (area.containsMouse ? Qt.lighter(Theme.accent, 1.1) : Theme.accent) : (area.containsMouse ? Qt.lighter(Theme.card, 1.35) : Qt.lighter(Theme.card, 1.15))
  border.color: accent ? "transparent" : Theme.outline
  border.width: accent ? 0 : 1
  opacity: enabled_ ? 1 : 0.45

  Text {
    id: t
    anchors.centerIn: parent
    text: root.label
    color: root.accent ? Theme.onAccent : Theme.text
    font.pointSize: Theme.fontM
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: root.enabled_ ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (root.enabled_) root.clicked()
  }
}
