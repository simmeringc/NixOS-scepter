// Events: the merged security record — USB arrivals, unmatched outbound connections,
// persistence alerts, integrity failures, audit-flagged writes. The journal is
// volatile on this host, so this is the current boot plus whatever LAUREL retains.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Security events (7 days)"
      EventList {
        width: parent.width
        rows: (Store.events || []).slice(0, 120)
        emptyText: "no events recorded this boot"
      }
    }
  }
}
