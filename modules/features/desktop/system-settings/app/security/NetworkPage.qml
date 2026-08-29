// Network: both directions. Outbound is OpenSnitch, which is visibility and not
// enforcement. Inbound is the system firewall, which is the one that actually refuses
// traffic. Mode changes are real configuration changes and go through the confirmation
// first.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var net: (SecurityStore.overview || {}).network || {}
  readonly property var fw: (SecurityStore.overview || {}).firewall || {}
  readonly property bool fwLoaded: ((SecurityStore.overview || {}).firewall || null) !== null

  // "tcp/22000, udp/21027", or a dash when the list is empty. Ports read as proto/port
  // throughout this card, because 22000 is open on both and they are not the same hole.
  function ports(list) {
    if (!list || list.length === 0)
      return "—";
    return list.map(p => p.proto + "/" + p.port).join(", ");
  }

  function ranges(list) {
    if (!list || list.length === 0)
      return "—";
    return list.map(r => r.proto + "/" + r.from + "-" + r.to).join(", ");
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      // Named like every other card: what provides this. NixOS's own firewall module
      // rather than a separate program, so the option is the name worth knowing, and
      // the backend comes from the config so the label cannot go stale.
      title: "Inbound firewall (networking.firewall, " + (flick.fw.backend || "…") + ")"
      dotState: !flick.fwLoaded ? "off" : (flick.fw.enabled && flick.fw.daemon === "active" ? "ok" : "bad")
      info: "firewall.inbound"

      KVRow {
        k: "Status"
        v: !flick.fwLoaded ? "loading" : (!flick.fw.enabled ? "disabled" : flick.fw.daemon === "active" ? "active, default deny" : flick.fw.daemon)
        vColor: (flick.fwLoaded && (!flick.fw.enabled || flick.fw.daemon !== "active")) ? Theme.error : Theme.text
      }
      KVRow {
        k: "Open, in use"
        v: flick.ports(flick.fw.reachable)
        info: "firewall.reachable"
      }
      KVRow {
        k: "Open, unused"
        v: flick.ports(flick.fw.idle)
        info: "firewall.idle"
      }
      KVRow {
        k: "Port ranges"
        v: flick.ranges(flick.fw.ranges)
        info: "firewall.ranges"
      }
      KVRow {
        k: "Closed to LAN"
        v: String((flick.fw.shielded || []).length)
        info: "firewall.shielded"
      }
      KVRow {
        k: "Trusted"
        v: (flick.fw.trusted || []).length ? (flick.fw.trusted || []).join(", ") : "—"
        info: "firewall.trusted"
      }
    }

    Card {
      width: parent.width
      title: "Outbound connections (OpenSnitch)"
      dotState: SecurityStore.health("network")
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
        k: "Unmatched, 24h"
        // In observe mode a catch-all rule matches everything, so this count is
        // structurally zero. Saying "not applicable" beats printing a 0 that reads as
        // "nothing talked to the network all day".
        v: net.observe ? "not applicable in observe mode" : String(net.events_24h || 0)
        info: "network.events24h"
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Open review interface"
          onClicked: SecurityStore.detach(["opensnitch-gui"])
        }
        AButton {
          label: "Switch to prompting"
          enabled_: net.mode !== "prompt"
          disabledReason: "Already prompting on unmatched connections."
          onClicked: Modals.confirm({
            title: "Ask about every unmatched connection",
            body: "Drops the catch-all allow rule and starts the review interface at login, so connections matching no rule wait for you to allow or deny them. Stricter, and much noisier: with no rules yet, expect a prompt for almost everything at first.\n\nThis edits your host configuration and rebuilds.",
            detail: "security-manager config set opensnitch.mode prompt",
            actionLabel: "Open the change",
            run: () => SecurityStore.term("security-manager config set opensnitch.mode prompt")
          })
        }
        AButton {
          label: "Switch to observe"
          enabled_: net.mode !== "log-only"
          disabledReason: "Already observing without prompting."
          onClicked: Modals.confirm({
            title: "Watch without prompting",
            body: "Declares a catch-all allow rule, so every connection matches something and nothing is ever asked about or blocked. The monitor keeps attributing and recording outbound connections.\n\nThis edits your host configuration and rebuilds.",
            detail: "security-manager config set opensnitch.mode log-only",
            actionLabel: "Open the change",
            run: () => SecurityStore.term("security-manager config set opensnitch.mode log-only")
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
        rows: SecurityStore.evFiltered("network", 25)
        emptyText: net.observe ? "Nothing to answer: observe mode matches every connection." : "Nothing this boot."
      }
    }
  }
}
