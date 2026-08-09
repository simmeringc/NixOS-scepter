// Shared event list rendering: time, source, message; critical rows in the error
// color. Pages pass a pre-filtered slice of Store.events.
import QtQuick
import qs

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
      spacing: Theme.padS

      Text {
        text: Store.fmtTs(modelData.ts)
        color: Theme.subtext
        font.pointSize: Theme.fontS
        font.family: "monospace"
        width: 86
      }
      Text {
        text: modelData.source
        color: Theme.subtext
        font.pointSize: Theme.fontS
        width: 78
        elide: Text.ElideRight
      }
      Text {
        text: modelData.text
        color: modelData.severity === "critical" ? Theme.error : Theme.text
        font.pointSize: Theme.fontM
        elide: Text.ElideRight
        width: 760
      }
    }
  }
}
