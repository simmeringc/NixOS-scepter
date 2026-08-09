// Content card: the console's basic grouping surface. Children land in a padded
// column below the optional title row.
import QtQuick
import qs

Rectangle {
  id: root
  property string title: ""
  property string dotState: ""
  default property alias content: inner.children

  color: Theme.card
  radius: Theme.radius
  border.color: Theme.outline
  border.width: 1
  implicitHeight: col.implicitHeight + Theme.pad * 2
  implicitWidth: col.implicitWidth + Theme.pad * 2

  Column {
    id: col
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: Theme.pad
    spacing: Theme.padS

    Row {
      spacing: Theme.padS
      visible: root.title !== ""
      StatusDot {
        visible: root.dotState !== ""
        state_: root.dotState
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        text: root.title
        color: Theme.text
        font.pointSize: Theme.fontL
        font.bold: true
      }
    }

    Column {
      id: inner
      width: parent.width
      spacing: Theme.padS
    }
  }
}
