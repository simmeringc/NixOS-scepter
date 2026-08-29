// Shared event list rendering: time, source, message; critical rows in the error
// color. Pages pass a pre-filtered slice of SecurityStore.events.
import QtQuick
import qs
import qs.security

Column {
  property var rows: []
  property string emptyText: "no events recorded"
  spacing: 3

  Text {
    visible: rows.length === 0
    text: emptyText
    color: Theme.subtext
    font.pointSize: Theme.fontM
  }

  Repeater {
    model: rows
    delegate: Row {
      required property var modelData
      width: parent.width
      spacing: Theme.padS

      Text {
        text: SecurityStore.fmtTs(modelData.ts)
        color: Theme.subtext
        font.pointSize: Theme.fontS
        font.family: "monospace"
        width: 112
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        text: modelData.source
        color: Theme.subtext
        font.pointSize: Theme.fontS
        width: 92
        elide: Text.ElideRight
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        text: modelData.text
        color: modelData.severity === "critical" ? Theme.error : Theme.text
        font.pointSize: Theme.fontM
        elide: Text.ElideRight
        width: parent.width - 112 - 92 - Theme.padS * 2
        anchors.verticalCenter: parent.verticalCenter
      }
    }
  }
}
