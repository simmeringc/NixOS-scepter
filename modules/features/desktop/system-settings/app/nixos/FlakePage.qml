// Flake: what this configuration is pinned to, and how old each pin is. Read-only, and
// that is a design decision rather than a missing feature. See NixosDocs "flake.updates".
import QtQuick
import qs
import qs.nixos

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var inputs: (NixosStore.flake || {}).inputs || []

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Locked inputs"
      info: "flake.inputs"
      dotState: NixosStore.health("flake")
      constrain: false

      Text {
        width: parent.width
        visible: flick.inputs.length === 0
        text: NixosStore.refreshing ? "reading the lock file..." : "No inputs read. Check that the flake path in /etc/nixos-manager/config.json is right."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }

      Repeater {
        model: flick.inputs
        delegate: Item {
          required property var modelData
          width: parent.width
          height: 26

          // A dot for a direct input, nothing for one pulled in by another input. Which
          // inputs you chose and which arrived by transitive dependency is worth seeing.
          Rectangle {
            x: 2
            anchors.verticalCenter: parent.verticalCenter
            width: 5
            height: 5
            radius: 2.5
            visible: modelData.direct
            color: Theme.subtext
          }
          Text {
            x: 16
            width: 150
            anchors.verticalCenter: parent.verticalCenter
            text: modelData.name
            color: modelData.direct ? Theme.text : Theme.subtext
            font.pointSize: Theme.fontM
            elide: Text.ElideRight
          }
          Text {
            x: 172
            width: 130
            anchors.verticalCenter: parent.verticalCenter
            text: (modelData.rev || "?").substring(0, 12)
            color: Theme.subtext
            font.pointSize: Theme.fontS
            font.family: "monospace"
          }
          Text {
            x: 308
            width: 110
            anchors.verticalCenter: parent.verticalCenter
            text: modelData.age_days === null ? "?" : (modelData.age_days + " days old")
            color: (modelData.age_days || 0) > 60 ? Theme.warn : Theme.subtext
            font.pointSize: Theme.fontS
          }
          Text {
            x: 424
            width: Math.max(40, parent.width - 424)
            anchors.verticalCenter: parent.verticalCenter
            text: (modelData.owner && modelData.repo) ? (modelData.owner + "/" + modelData.repo + (modelData.ref ? (" @ " + modelData.ref) : "")) : (modelData.type || "")
            color: Theme.off
            font.pointSize: Theme.fontS
            elide: Text.ElideRight
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Changing any of this is the Security section's job"
      info: "flake.updates"

      Text {
        width: parent.width
        text: "There is no update button on this page on purpose. Bumping the lock is the single moment this entire operating system changes, and it goes through a candidate branch, a build that is never switched to, a vulnerability scan, an agent review and a quarantine clock before anything is applied.\n\nA button here would skip all of it."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
      AButton {
        label: "Open the Security section"
        // Navigation within the one window, not a sibling app launch.
        onClicked: Nav.current = "security:overview"
      }
    }
  }
}
