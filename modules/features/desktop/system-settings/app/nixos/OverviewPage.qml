// NixOS overview: where the system stands, in one screen. One clickable tile per
// surface, then the two facts that belong to no single page.
import QtQuick
import qs
import qs.nixos

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var tiles: [
    { key: "generations", label: "Generations", info: "generations.what" },
    { key: "store", label: "Store", info: "store.disks" },
    { key: "flake", label: "Flake", info: "flake.inputs" }
  ]

  function lines(key) {
    var o = NixosStore.overview || {};
    switch (key) {
    case "generations": {
      var g = o.generations || {};
      var cur = g.current || {};
      var missing = g.missing || 0;
      return [(g.total === undefined ? "?" : g.total) + " generations, current is " + (cur.number === undefined ? "?" : cur.number), missing > 0 ? missing + " with a collected store path" : (cur.subject || cur.label || "")];
    }
    case "store": {
      var nix = NixosStore.disk("/nix");
      var boot = NixosStore.disk("/boot");
      if (!nix.size)
        return ["reading disk...", ""];
      return [Theme.bytes(nix.used) + " used of " + Theme.bytes(nix.size) + " on the store", "/boot " + Theme.bytes(boot.used) + " of " + Theme.bytes(boot.size)];
    }
    case "flake": {
      var f = o.flake || {};
      var st = f.stalest || {};
      if (f.inputs === undefined)
        return ["reading lock...", ""];
      return [f.inputs + " inputs pinned", st.name ? ("oldest pin: " + st.name + ", " + st.age_days + " days") : ""];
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
          border.color: NixosStore.health(modelData.key) === "bad" ? Theme.error : Theme.outline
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
                state_: NixosStore.health(modelData.key)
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
            // Keys are section-qualified in the monolith.
            onClicked: Nav.current = "nixos:" + modelData.key
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "This system"
      info: "overview.current"
      dotState: NixosStore.health("generations")

      KVRow {
        k: "Current generation"
        v: {
          var c = ((NixosStore.overview || {}).generations || {}).current;
          return c ? (c.number + "  " + (c.label || "")) : "?";
        }
      }
      KVRow {
        k: "Running right now"
        v: {
          var b = ((NixosStore.overview || {}).generations || {}).booted;
          var c = ((NixosStore.overview || {}).generations || {}).current;
          if (!b)
            return "not identified";
          if (c && b.number === c.number)
            return b.number + "  (same, nothing pending)";
          return b.number + "  (reboot to reach " + (c ? c.number : "?") + ")";
        }
        vColor: {
          var b = ((NixosStore.overview || {}).generations || {}).booted;
          var c = ((NixosStore.overview || {}).generations || {}).current;
          return (b && c && b.number !== c.number) ? Theme.warn : Theme.text;
        }
      }
      KVRow {
        k: "Kernel"
        v: {
          var b = ((NixosStore.overview || {}).generations || {}).booted;
          return b ? (b.kernel || "?") : "?";
        }
      }
      KVRow {
        k: "Built from"
        v: {
          var c = ((NixosStore.overview || {}).generations || {}).current;
          if (!c)
            return "?";
          return (c.subject || c.rev || "no commit recorded") + (c.dirty ? "  [dirty tree]" : "");
        }
        info: "generations.subject"
        wrap: true
      }
    }

    Card {
      width: parent.width
      title: "Updates live in the Security section"
      info: "flake.updates"

      Text {
        width: parent.width
        text: "Nothing in this section changes what version of anything you run. Bumping the flake lock is the one moment the whole operating system changes, and it goes through the security tooling: a candidate branch, a build, a CVE scan, and a quarantine clock."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
      AButton {
        label: "Open the Security section"
        // Navigation within the one window: the security section lives in this same
        // sidebar now, so this is a page switch, not a sibling app launch.
        onClicked: Nav.current = "security:overview"
      }
    }
  }
}
