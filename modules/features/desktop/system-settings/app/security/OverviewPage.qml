// Security overview: the whole posture at a glance. One clickable tile per surface,
// each with its own explanation, then the events worth waking up for. Tiles navigate
// with section-qualified keys, the monolith's Nav convention.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var tiles: [
    { key: "updates", label: "Updates", info: "updates.pipeline" },
    { key: "network", label: "Network", info: "network.firewall" },
    { key: "usb", label: "USB", info: "usb.allowlist" },
    { key: "audit", label: "Audit", info: "audit.recorder" },
    { key: "persistence", label: "Persistence", info: "persistence.surfaces" },
    { key: "integrity", label: "Integrity", info: "integrity.hardening" },
    { key: "privacy", label: "Privacy", info: "privacy.mic" },
    { key: "vault", label: "Vault", info: "vault.secrets" }
  ]

  function lines(key) {
    var o = SecurityStore.overview || {};
    switch (key) {
    case "updates": {
      var p = o.pipeline || {};
      var n = (p.candidates || []).length;
      return [(p.state || "loading") + ", " + n + (n === 1 ? " candidate" : " candidates"), ((o.firmware || {}).pending || 0) + " firmware pending"];
    }
    case "network": {
      var n2 = o.network || {};
      var f = o.firewall;
      // Second line is the inbound half, which is the one that actually blocks. Falls
      // back to the outbound count while the slow tier has not answered yet.
      var inbound = !f ? ((n2.events_24h || 0) + " unmatched in a day") : !f.enabled ? "inbound firewall OFF" : ((f.reachable || []).length + " ports open and answering");
      return [(n2.mode || "unknown") + " outbound, monitor " + (n2.daemon || "unknown"), inbound];
    }
    case "usb": {
      var u = o.usb || {};
      return [(u.mode || "unknown") + " enforcement", ((u.devices || []).length) + " attached, " + ((u.blocked || []).length) + " blocked"];
    }
    case "audit": {
      var a = o.audit || {};
      if (!a.readable)
        return [a.enabled ? "recording" : "off", "log not readable"];
      var r = a.retention_min || 0;
      var rt = r === 0 ? "unknown history" : r < 90 ? r + " minutes of history" : r < 2880 ? Math.round(r / 60) + " hours of history" : Math.round(r / 1440) + " days of history";
      return [a.enabled ? "recording" : "off", rt];
    }
    case "persistence": {
      var pe = o.persistence || {};
      var un = pe.undeclared;
      return [(pe.declared === null || pe.declared === undefined ? "?" : pe.declared) + " entries placed by the config", (un === null || un === undefined ? "?" : un) + " undeclared"];
    }
    case "integrity": {
      var i = o.integrity || {};
      var miss = (i.cmdline_missing || []).length;
      var vres = SecurityStore.timerInfo("nix-store-verify.timer").result;
      return [miss === 0 ? "boot parameters applied" : miss + " parameters missing", "store verify " + (vres === "success" ? "clean" : (vres || "unknown"))];
    }
    case "privacy": {
      var pr = o.privacy || {};
      if (pr.unavailable)
        return ["detection unavailable", ""];
      var m = (pr.mic || {}).active, c = (pr.cam || {}).active;
      // Second line gives up the camera state when the dot has stopped watching: an
      // ambient warning that is off outranks "camera idle" on a machine with no camera,
      // and it is the one privacy fact you cannot learn by looking at the bar.
      var dotOff = (pr.indicator || {}).watching === false;
      return [m ? "microphone in use by " + (((pr.mic || {}).apps || []).join(", ") || "unknown") : "microphone idle",
              dotOff ? "bar indicator NOT watching" : (c ? "camera in use" : "camera idle")];
    }
    case "vault": {
      var s = o.secrets || {};
      var restic = ((o.backups || {}).restic || []);
      var live = restic.some(t => (t.load || "") !== "not-found");
      return [(s.age_key_present ? "key present" : "key missing") + ", " + (s.secrets_mounted ? "secrets decrypted" : "secrets not decrypted"), live ? "backups scheduled" : "backups not scheduled yet"];
    }
    }
    return ["", ""];
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Flow {
      width: parent.width
      spacing: Theme.pad

      Repeater {
        model: flick.tiles
        delegate: Rectangle {
          required property var modelData
          width: (col.width - Theme.pad) / 2
          height: 104
          radius: Theme.radius
          color: tileArea.containsMouse ? Theme.cardHi : Theme.card
          border.color: SecurityStore.health(modelData.key) === "bad" ? Theme.error : Theme.outline
          border.width: 1

          Column {
            anchors.fill: parent
            anchors.margins: Theme.pad
            spacing: 5
            // Above the tile's own click area, so the info dot gets its clicks.
            z: 1

            Row {
              spacing: Theme.padS
              width: parent.width
              StatusDot {
                state_: SecurityStore.health(modelData.key)
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                text: modelData.label
                color: Theme.text
                font.pointSize: Theme.fontL
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
              InfoDot {
                topic: modelData.info
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            Text {
              text: flick.lines(modelData.key)[0]
              color: Theme.text
              font.pointSize: Theme.fontM
              elide: Text.ElideRight
              width: parent.width
            }
            Text {
              text: flick.lines(modelData.key)[1]
              color: Theme.subtext
              font.pointSize: Theme.fontM
              elide: Text.ElideRight
              width: parent.width
            }
          }

          MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // The info dot sits above this and takes its own clicks.
            onClicked: Nav.current = "security:" + modelData.key
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Critical events"
      info: "overview.events"
      constrain: false

      EventList {
        width: parent.width
        rows: (SecurityStore.events || []).filter(e => e.severity === "critical").slice(0, 10)
        emptyText: "None recorded this boot. Quiet is the expected state."
      }
    }
  }
}
