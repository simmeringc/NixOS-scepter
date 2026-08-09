// Audit: the auditd + LAUREL flight recorder. A black box, not an alarm — this page
// answers "is it recording" and gives the forensics door; the feed below shows only
// audit-flagged persistence writes and module loads (the exec firehose stays out).
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  readonly property var audit: (Store.overview || {}).audit || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Flight recorder (auditd + LAUREL)"
      dotState: Store.health("audit")

      KVRow {
        k: "Recorder"
        v: audit.enabled ? "enabled" : "disabled"
      }
      KVRow {
        k: "Log readable"
        v: audit.readable ? "yes" : "no (needs the read ACL switch-activated)"
        vColor: audit.readable ? Theme.text : Theme.warn
      }
      KVRow {
        k: "Log size"
        v: Math.round((audit.log_bytes || 0) / 1024) + " KB (rotates at ~4.9 MB × 10)"
      }
      KVRow {
        k: "Last write"
        v: audit.log_mtime ? Store.fmtTs(audit.log_mtime) : "?"
      }
      KVRow {
        k: "Last event"
        v: audit.last_event ? Store.fmtTs(audit.last_event) : "?"
      }
      Row {
        spacing: Theme.padS
        AButton {
          label: "Open recorder (last 500)"
          enabled_: audit.readable === true
          onClicked: Store.term("tail -n 500 /var/log/laurel/audit.log | jq -C . | less -R")
        }
        AButton {
          label: "Persistence writes only"
          enabled_: audit.readable === true
          onClicked: Store.term("tail -n 5000 /var/log/laurel/audit.log | jq -C 'select((.SYSCALL.key? // \"\") | tostring | test(\"persist|modules\"))' | less -R")
        }
      }
    }

    Card {
      width: parent.width
      title: "Audit-flagged events"
      EventList {
        width: parent.width
        rows: Store.evFiltered("audit", 25)
        emptyText: audit.readable ? "none in the retained window" : "unavailable until the log is readable"
      }
    }
  }
}
