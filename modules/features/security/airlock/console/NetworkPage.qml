// Network: OpenSnitch. Visibility, not enforcement (Linux has no app identity; the
// value is seeing the surprise phone-home). Mode changes go through `airlock config
// set` in a terminal: diff, confirm, switch.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  readonly property var net: (Store.overview || {}).network || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Outbound firewall (OpenSnitch)"
      dotState: Store.health("network")

      KVRow {
        k: "Mode"
        v: net.mode || "?"
      }
      KVRow {
        k: "Daemon"
        v: net.daemon || "?"
        vColor: net.daemon === "active" ? Theme.text : Theme.error
      }
      KVRow {
        k: "Review UI"
        v: net.ui === "active" ? "running" : "on demand (log-only mode)"
      }
      KVRow {
        k: "Outbound events, 24h"
        v: String(net.events_24h || 0)
      }
      Text {
        text: net.mode === "log-only" ? "log-only: the daemon allows and logs; nothing prompts. The count above is connections with no matching rule." : "prompt: the UI answers per connection; unmatched events land there, not in this count."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Open review UI"
          onClicked: Store.detach(["systemctl", "--user", "start", "opensnitch-ui"])
        }
        AButton {
          label: "Switch to prompt mode"
          enabled_: net.mode !== "prompt"
          onClicked: Store.term("airlock config set opensnitch.mode prompt")
        }
        AButton {
          label: "Switch to log-only"
          enabled_: net.mode !== "log-only"
          onClicked: Store.term("airlock config set opensnitch.mode log-only")
        }
      }
    }

    Card {
      width: parent.width
      title: "Recent outbound (no matching rule)"
      EventList {
        width: parent.width
        rows: Store.evFiltered("network", 25)
        emptyText: "none this boot"
      }
    }
  }
}
