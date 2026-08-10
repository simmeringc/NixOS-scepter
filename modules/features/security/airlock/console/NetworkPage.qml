// Network: outbound connection monitoring. Visibility, not enforcement. Mode changes
// are real configuration changes and go through the confirmation first.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var net: (Store.overview || {}).network || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Outbound connections (OpenSnitch)"
      dotState: Store.health("network")
      info: "network.firewall"

      KVRow {
        k: "Mode"
        v: net.mode || "unknown"
        info: "network.mode"
      }
      KVRow {
        k: "Monitor"
        v: net.daemon || "unknown"
        vColor: net.daemon === "active" ? Theme.text : Theme.error
      }
      KVRow {
        k: "Review interface"
        v: net.ui === "active" ? "running" : "started on demand"
      }
      KVRow {
        k: "Unmatched, last day"
        v: String(net.events_24h || 0)
        info: "network.events24h"
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Open review interface (opensnitch-ui)"
          onClicked: Store.detach(["systemctl", "--user", "start", "opensnitch-ui"])
        }
        AButton {
          label: "Switch to prompting"
          enabled_: net.mode !== "prompt"
          disabledReason: "Already prompting on unmatched connections."
          onClicked: Modals.confirm({
            title: "Ask about every unmatched connection",
            body: "Starts the review interface at login and prompts you to allow or deny connections that match no rule. Stricter, and much noisier: with no rules yet, expect a prompt for almost everything at first.\n\nThis edits your host configuration and rebuilds.",
            detail: "airlock config set opensnitch.mode prompt",
            actionLabel: "Open the change",
            run: () => Store.term("airlock config set opensnitch.mode prompt")
          })
        }
        AButton {
          label: "Switch to log only"
          enabled_: net.mode !== "log-only"
          disabledReason: "Already logging without prompting."
          onClicked: Modals.confirm({
            title: "Log connections without prompting",
            body: "The monitor keeps attributing and logging outbound connections, but nothing pops up and nothing is blocked.\n\nThis edits your host configuration and rebuilds.",
            detail: "airlock config set opensnitch.mode log-only",
            actionLabel: "Open the change",
            run: () => Store.term("airlock config set opensnitch.mode log-only")
          })
        }
      }
    }

    Card {
      width: parent.width
      title: "Recent unmatched connections"
      info: "network.events24h"
      constrain: false

      EventList {
        width: parent.width
        rows: Store.evFiltered("network", 25)
        emptyText: "Nothing this boot."
      }
    }
  }
}
