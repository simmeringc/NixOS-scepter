// Audit: the flight recorder. A black box, not an alarm. This page answers "is it
// recording, and how far back can it answer" and gives the forensics door.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var audit: (SecurityStore.overview || {}).audit || {}
  readonly property int ret: audit.retention_min || 0
  readonly property bool retThin: ret > 0 && ret < 90

  function retText() {
    if (!ret)
      return "unknown";
    if (ret < 90)
      return ret + " minutes";
    if (ret < 2880)
      return Math.round(ret / 60) + " hours";
    return Math.round(ret / 1440) + " days";
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Flight recorder (auditd + LAUREL)"
      dotState: SecurityStore.health("audit")
      info: "audit.recorder"

      KVRow {
        k: "Recording"
        v: audit.enabled ? (audit.daemon === "active" ? "yes" : "configured, service " + (audit.daemon || "unknown")) : "disabled"
        vColor: audit.daemon === "active" ? Theme.text : Theme.error
      }
      KVRow {
        k: "History held"
        v: flick.retText()
        info: "audit.retention"
        vColor: flick.retThin ? Theme.error : Theme.text
      }
      KVRow {
        k: "Readable here"
        v: audit.readable ? "yes" : "no, needs the access grant applied"
        info: "audit.readable"
        vColor: audit.readable ? Theme.text : Theme.warn
      }
      KVRow {
        k: "Current log"
        v: Math.round((audit.log_bytes || 0) / 1024) + " KB"
      }
      KVRow {
        k: "Last write"
        v: audit.log_mtime ? SecurityStore.fmtTs(audit.log_mtime) : "unknown"
      }

      Text {
        visible: flick.retThin
        text: "The recorder holds less than two hours. Every program execution is logged and development work floods it, so evidence rolls off long before anyone thinks to look. The rotation budget was raised to about a gigabyte; that takes effect at the next reboot, because the audit service refuses to restart while running."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Browse the recorder"
          enabled_: audit.readable === true
          disabledReason: "The log is not readable by this account yet."
          onClicked: SecurityStore.term("tail -n 500 /var/log/laurel/audit.log | jq -C . | less -R")
        }
        AButton {
          label: "Persistence writes only"
          enabled_: audit.readable === true
          disabledReason: "The log is not readable by this account yet."
          onClicked: SecurityStore.term("grep -h -F -e '\"key\":\"persist\"' -e '\"key\":\"modules\"' /var/log/laurel/audit.log* | jq -C . | less -R")
        }
      }
    }

    Card {
      width: parent.width
      title: "Flagged writes"
      info: "audit.flagged"
      constrain: false

      EventList {
        width: parent.width
        rows: SecurityStore.evFiltered("audit", 25)
        emptyText: audit.readable ? "Nothing flagged in the retained window." : "Unavailable until the log is readable."
      }
    }
  }
}
