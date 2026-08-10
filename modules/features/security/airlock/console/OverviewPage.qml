// Overview: the whole posture at a glance. One clickable tile per surface (dot +
// two summary lines, click-through to the page) and the recent critical events.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  function summary(key) {
    var o = Store.overview || {};
    switch (key) {
    case "updates": {
      var p = o.pipeline || {};
      var f = o.firmware || {};
      return [(p.state || "…") + " · " + ((p.candidates || []).length) + " candidate(s)", (f.pending || 0) + " firmware pending"];
    }
    case "network": {
      var n = o.network || {};
      return ["mode " + (n.mode || "?") + " · daemon " + (n.daemon || "?"), (n.events_24h || 0) + " outbound events / 24h"];
    }
    case "usb": {
      var u = o.usb || {};
      return ["mode " + (u.mode || "?"), ((u.devices || []).length) + " devices · " + ((u.blocked || []).length) + " blocked"];
    }
    case "audit": {
      var a = o.audit || {};
      var ret = a.retention_min ? (a.retention_min < 90 ? a.retention_min + " min retention (!)" : Math.round(a.retention_min / 60) + "h retention") : "";
      return [a.enabled ? "flight recorder on" : "off", a.readable ? ret : "log not readable"];
    }
    case "persistence": {
      var pe = o.persistence || {};
      var u2 = pe.undeclared;
      return [(pe.declared === null || pe.declared === undefined ? "?" : pe.declared) + " declared entries", (u2 === null || u2 === undefined ? "?" : u2) + " undeclared" + (u2 > 0 ? " (!)" : "")];
    }
    case "integrity": {
      var i = o.integrity || {};
      var miss = (i.cmdline_missing || []).length;
      var vres = Store.timerInfo("nix-store-verify.timer").result || "?";
      return [miss === 0 ? "hardening params live" : miss + " kernel params missing", "weekly store verify: " + (vres === "success" ? "ok" : vres)];
    }
    case "privacy": {
      var pr = o.privacy || {};
      if (pr.unavailable)
        return ["backend unavailable", ""];
      var mic = (pr.mic || {}).active, cam = (pr.cam || {}).active;
      return [mic ? ("MIC LIVE: " + (((pr.mic || {}).apps || []).join(", ") || "?")) : "mic idle", cam ? "CAMERA LIVE" : "camera idle"];
    }
    case "vault": {
      var s = o.secrets || {};
      var b = o.backups || {};
      var resticOff = ((b.restic || [])[0] || {}).last === "" || ((b.restic || []).length === 0);
      return [(s.age_key_present ? "age key ok" : "AGE KEY MISSING") + " · " + (s.secrets_mounted ? "secrets mounted" : "NOT MOUNTED"), resticOff ? "restic scaffolded (awaiting B2)" : "restic scheduled"];
    }
    }
    return ["", ""];
  }

  function label(key) {
    return key === "usb" ? "USB" : key.charAt(0).toUpperCase() + key.slice(1);
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Flow {
      width: parent.width
      spacing: Theme.pad

      Repeater {
        model: Store.surfaces
        delegate: Rectangle {
          required property var modelData
          width: (col.width - Theme.pad) / 2
          height: 96
          radius: Theme.radius
          color: tileArea.containsMouse ? Qt.lighter(Theme.card, 1.15) : Theme.card
          border.color: Store.health(modelData) === "bad" ? Theme.error : Theme.outline
          border.width: 1

          Column {
            anchors.fill: parent
            anchors.margins: Theme.pad
            spacing: 4

            Row {
              spacing: Theme.padS
              StatusDot {
                state_: Store.health(modelData)
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                text: flick.label(modelData)
                color: Theme.text
                font.pointSize: Theme.fontL
                font.bold: true
              }
            }
            Text {
              text: flick.summary(modelData)[0]
              color: Theme.text
              font.pointSize: Theme.fontM
              elide: Text.ElideRight
              width: parent.width
            }
            Text {
              text: flick.summary(modelData)[1]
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
            onClicked: Nav.current = modelData
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Critical events"
      EventList {
        width: parent.width
        rows: (Store.events || []).filter(e => e.severity === "critical").slice(0, 10)
        emptyText: "none recorded this boot — quiet is the expected state"
      }
    }
  }
}
