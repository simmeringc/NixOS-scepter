// Storage overview: the five signals that together answer "is my data okay?", in the
// order the storage-health plan lists them, each one a click-through to the page that
// explains it.
//
// This page is the plan's opening table made live. That table had a column headed "Today"
// whose entries were "surfaced nowhere", "no scrub configured", "smartd not enabled;
// nothing watches any disk", and it scored one and a half signals out of five. The point of
// the page is that a reader can now tell at a glance which of the five are actually
// answered, including the ones that are not.
import QtQuick
import qs
import qs.storage

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var v: StorageStore.vault
  readonly property var live: (StorageStore.repos || []).filter(r => r.scheduled)

  // One line per signal. `state` is the dot, `to` is where clicking lands: a
  // section-qualified Nav key, since these pages live inside the monolith.
  readonly property var signals_: [
    {
      label: "A backup ran, and it worked",
      state: StorageStore.health("backups"),
      to: "storage:backups",
      value: flick.live.length === 0 ? "no jobs scheduled yet" : (flick.live.filter(r => r.last).length === 0 ? "scheduled, never completed" : "last run " + StorageStore.fmtWhen(Math.max.apply(null, flick.live.map(r => r.last || 0))))
    },
    {
      label: "The cloud copy is not rotting",
      state: StorageStore.health("snapshots"),
      to: "storage:snapshots",
      value: StorageStore.snapshotsFetched > 0 ? ((StorageStore.snapshots || []).filter(s => s.reachable).reduce((a, s) => a + (s.count || 0), 0)) + " snapshots, listed " + StorageStore.fmtWhen(StorageStore.snapshotsFetched) : "no list fetched yet"
    },
    {
      label: "No file has rotted on the archive",
      state: StorageStore.health("vault"),
      to: "storage:vault",
      value: !flick.v.configured ? "no archive disk configured" : !flick.v.mounted ? "the disk is not mounted" : (flick.v.scrub || {}).ever_run === false ? "never scrubbed" : (flick.v.scrub || {}).available ? ((flick.v.scrub.errors || 0) === 0 ? "clean, " + (flick.v.scrub.state || "?") : flick.v.scrub.errors + " errors found") : "not collected yet"
    },
    {
      label: "No drive is failing",
      state: StorageStore.health("disks"),
      to: "storage:disks",
      value: (StorageStore.disks || []).filter(d => d.smart && d.smart.available).length === 0 ? "no drive has been checked yet" : (StorageStore.disks || []).filter(d => d.smart && d.smart.available).length + " drives checked, " + (StorageStore.disks || []).filter(d => d.smart && d.smart.verdict === "PASSED").length + " passing"
    },
    {
      label: "The encrypted disk is where you left it",
      state: !flick.v.configured ? "off" : flick.v.mounted ? "ok" : "off",
      to: "storage:vault",
      value: !flick.v.configured ? "not configured" : flick.v.mounted ? "unlocked and mounted at " + flick.v.mount : flick.v.unlocked ? "unlocked, not mounted" : "locked"
    }
  ]

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Is my data okay?"
      dotState: StorageStore.worst()
      info: "overview.question"

      Repeater {
        model: flick.signals_
        delegate: Rectangle {
          id: sigRow
          required property var modelData
          width: parent.width
          height: sigText.implicitHeight + Theme.padS * 1.6
          radius: Theme.radius - 3
          color: sigArea.containsMouse ? Theme.cardHi : "transparent"

          Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Theme.padS
            anchors.right: parent.right
            anchors.rightMargin: Theme.padS
            spacing: Theme.padS

            StatusDot {
              state_: sigRow.modelData.state
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              id: sigText
              text: sigRow.modelData.label
              color: Theme.text
              font.pointSize: Theme.fontM
              width: 260
              elide: Text.ElideRight
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              text: sigRow.modelData.value
              color: sigRow.modelData.state === "bad" ? Theme.error : sigRow.modelData.state === "warn" ? Theme.warn : Theme.subtext
              font.pointSize: Theme.fontM
              anchors.verticalCenter: parent.verticalCenter
              elide: Text.ElideRight
              width: Math.max(0, parent.width - 260 - Theme.padS * 3 - 9)
            }
          }

          MouseArea {
            id: sigArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Nav.current = sigRow.modelData.to
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Where these numbers come from (disk-manager collect)"
      info: "overview.collector"
      dotState: StorageStore.collected > 0 ? "ok" : "off"

      KVRow {
        k: "Drives checked"
        v: StorageStore.collected > 0 ? StorageStore.fmtWhen(StorageStore.collected) + "  (" + StorageStore.fmtDate(StorageStore.collected) + ")" : "not yet; the collector runs every 15 minutes"
        vColor: StorageStore.collected > 0 ? Theme.text : Theme.warn
      }
      KVRow {
        k: "This window read"
        v: StorageStore.lastRefresh > 0 ? StorageStore.fmtWhen(StorageStore.lastRefresh / 1000) : "waiting"
      }
      KVRow {
        k: "Snapshot list"
        v: StorageStore.snapshotsFetched > 0 ? StorageStore.fmtWhen(StorageStore.snapshotsFetched) : "never fetched"
        vColor: StorageStore.snapshotsFetched > 0 ? Theme.text : Theme.subtext
        info: "snapshots.age"
      }

      Text {
        width: parent.width
        visible: StorageStore.collected === 0
        text: "Nothing has read the drives yet. The collector fires two minutes after boot and then every fifteen minutes; if this does not clear, check disk-manager-collect.service."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Refresh now"
          onClicked: StorageStore.refresh()
        }
        AButton {
          label: "Check the drives now"
          onClicked: StorageStore.term("sudo disk-manager collect")
        }
      }
    }

    Card {
      width: parent.width
      title: "Filesystems"
      info: "disks.usage"
      constrain: false

      Repeater {
        model: StorageStore.usage || []
        delegate: Item {
          required property var modelData
          width: parent.width
          height: bar.y + bar.height + 4

          Text {
            id: mountLabel
            text: modelData.mount + "   " + Theme.bytes(modelData.used) + " of " + Theme.bytes(modelData.size) + "   ·   " + Theme.bytes(modelData.avail) + " free"
            color: Theme.pctColor(modelData.used, modelData.size)
            font.pointSize: Theme.fontM
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: mountLabel.verticalCenter
            text: modelData.fstype + "   " + (modelData.size ? Math.round(modelData.used / modelData.size * 100) + "%" : "?")
            color: Theme.subtext
            font.pointSize: Theme.fontS
          }
          Rectangle {
            id: bar
            y: mountLabel.implicitHeight + 5
            width: parent.width
            height: 6
            radius: 3
            color: Theme.disabledFill
            Rectangle {
              width: modelData.size ? Math.max(2, parent.width * Math.min(1, modelData.used / modelData.size)) : 0
              height: parent.height
              radius: 3
              color: Theme.pctColor(modelData.used, modelData.size)
            }
          }
        }
      }

      Text {
        width: parent.width
        visible: (StorageStore.usage || []).length === 0
        text: "No filesystems reported. This one needs no privilege at all, so an empty list here means df itself failed."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
    }
  }
}
