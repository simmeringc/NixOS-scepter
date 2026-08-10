// Content card. Title row carries an optional health dot and an optional info button,
// so every group on every page can explain itself without the page repeating layout.
// Inner content is capped at a readable measure rather than stretching to the window
// width, which is what made key/value rows look like they had a stray tab in them.
import QtQuick
import qs

Rectangle {
  id: root
  property string title: ""
  property string dotState: ""
  property string info: ""
  // Set false for content that genuinely wants the full width (tables, event lists).
  property bool constrain: true
  default property alias content: inner.children

  color: Theme.card
  radius: Theme.radius
  border.color: Theme.outline
  border.width: 1
  implicitHeight: col.implicitHeight + Theme.pad * 2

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
      bottomPadding: 2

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
        anchors.verticalCenter: parent.verticalCenter
      }
      InfoDot {
        topic: root.info
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Column {
      id: inner
      width: root.constrain ? Math.min(parent.width, Theme.measure) : parent.width
      spacing: Theme.padS
    }
  }
}
