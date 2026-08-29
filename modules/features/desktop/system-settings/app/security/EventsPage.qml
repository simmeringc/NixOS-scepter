// Events: the merged security record across every surface.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Security record"
      info: "events.sources"
      constrain: false

      Text {
        text: (SecurityStore.events || []).length + " records from the last seven days, newest first."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }

      EventList {
        width: parent.width
        rows: (SecurityStore.events || []).slice(0, 120)
        emptyText: "Nothing recorded this boot."
      }
    }
  }
}
