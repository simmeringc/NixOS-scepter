// Persistence: what has installed itself to survive a reboot. The number that matters
// is undeclared, and it should be zero.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var pers: (SecurityStore.overview || {}).persistence || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Persistence surfaces (persistence-report)"
      dotState: SecurityStore.health("persistence")
      info: "persistence.surfaces"

      KVRow {
        k: "Placed by the config"
        v: pers.declared === null || pers.declared === undefined ? "unknown" : String(pers.declared)
      }
      KVRow {
        k: "Undeclared"
        v: pers.undeclared === null || pers.undeclared === undefined ? "unknown" : String(pers.undeclared)
        info: "persistence.undeclared"
        vColor: pers.undeclared > 0 ? Theme.error : Theme.good
      }

      Text {
        visible: pers.undeclared > 0
        text: "Open the report and account for every one. Each is either drift to declare in your configuration, or something that installed itself. A number you have explained is fine; a number you have not looked at is the problem."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }

      AButton {
        label: "Open the full report"
        onClicked: SecurityStore.term("persistence-report | ${PAGER:-less}")
      }
    }

    Card {
      width: parent.width
      title: "Live watches (systemd path units)"
      info: "persistence.alerts"

      Repeater {
        model: pers.watches || []
        delegate: KVRow {
          required property var modelData
          k: modelData.unit.replace(".path", "").replace("persist-", "")
          v: modelData.active === "active" ? "watching" : modelData.active
          vColor: modelData.active === "active" ? Theme.text : Theme.error
        }
      }
    }

    Card {
      width: parent.width
      title: "Alerts fired"
      constrain: false
      EventList {
        width: parent.width
        rows: SecurityStore.evFiltered("persistence", 20)
        emptyText: "No alerts this boot."
      }
    }
  }
}
