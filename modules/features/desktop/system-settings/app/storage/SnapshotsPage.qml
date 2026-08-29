// Snapshots: what is actually in the cloud, and the way back out of it. This is the page
// that took Backrest's place.
//
// It does NOT reimplement a file browser, and that restraint is the design. The
// storage-health plan rejected rebuilding Backrest's snapshot browser as "the expensive
// half, and the half where a custom UI loses to Dolphin over a restic mount". So this page
// lists snapshots and then hands the whole repository to the file manager as a read-only
// folder. Finding a file in a directory tree is a solved problem on this machine and a
// worse version of it is not worth writing.
//
// LISTVIEW, NOT REPEATER (2026-08-17_style-guide.md). A Repeater instantiates every delegate,
// so a repository with hundreds of snapshots would mean hundreds of live QML objects with
// their own bindings before the window could paint. Laid out with anchors - header on top,
// list filling the rest - rather than nesting a scrolling view inside a scrolling view.
import QtQuick
import qs
import qs.storage

Item {
  id: page

  readonly property var repos: StorageStore.repos || []
  property string current: ""

  readonly property var snaps: StorageStore.snapshotsFor(page.current)
  readonly property var rows: (page.snaps.list || [])

  // Land on the first repository that actually has something in it, so the page opens on
  // the useful one rather than on an empty archive.
  function pick() {
    if (page.current !== "" && StorageStore.snapshotsFor(page.current).repo)
      return;
    var withData = (StorageStore.snapshots || []).filter(s => (s.count || 0) > 0);
    if (withData.length > 0) {
      page.current = withData[0].repo;
      return;
    }
    if (page.repos.length > 0)
      page.current = page.repos[0].name;
  }

  Component.onCompleted: pick()
  Connections {
    target: StorageStore
    function onSnapChanged() {
      page.pick();
    }
  }

  Column {
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Restoring a file"
      dotState: StorageStore.health("snapshots")
      info: "snapshots.browse"
      constrain: false

      Text {
        width: parent.width
        text: "Browse mounts the whole repository as a read-only folder and opens it in Dolphin. Every snapshot is a directory named by its date; walk into the one you want, find the file, copy it out. That is the restore, and nothing you do in that window can write back."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      KVRow {
        k: "List fetched"
        v: StorageStore.snapshotsFetched > 0 ? StorageStore.fmtWhen(StorageStore.snapshotsFetched) + "   (" + StorageStore.fmtDate(StorageStore.snapshotsFetched) + ")" : "never"
        info: "snapshots.age"
        vColor: StorageStore.snapshotsFetched > 0 ? Theme.text : Theme.warn
        wrap: true
      }

      Row {
        spacing: Theme.padS

        // One chip per repository. Not a sidebar: there are two of these and there will
        // never be many, so a row of chips beats a second navigation column.
        Repeater {
          model: page.repos
          delegate: Rectangle {
            id: chip
            required property var modelData
            readonly property var s: StorageStore.snapshotsFor(modelData.name)
            readonly property bool active: page.current === modelData.name

            width: chipText.implicitWidth + Theme.pad * 2
            height: chipText.implicitHeight + Theme.padS * 2
            radius: Theme.radius - 2
            color: active ? Theme.selection : (chipArea.containsMouse ? Theme.cardHi : Qt.lighter(Theme.card, 1.08))
            border.width: 1
            border.color: active ? Theme.accent : Theme.outline

            Text {
              id: chipText
              anchors.centerIn: parent
              text: chip.modelData.name + (StorageStore.snapshotsFetched > 0 ? "  ·  " + (chip.s.reachable ? chip.s.count + " snapshots" : "unreachable") : "")
              color: chip.active ? Theme.text : Theme.subtext
              font.pointSize: Theme.fontM
              font.bold: chip.active
            }

            MouseArea {
              id: chipArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: page.current = chip.modelData.name
            }
          }
        }
      }

      Row {
        spacing: Theme.padS

        AButton {
          label: "Browse " + (page.current || "…") + " in Dolphin"
          accent: true
          enabled_: page.current !== ""
          disabledReason: "Choose a repository first."
          onClicked: StorageStore.browse(page.current)
        }
        AButton {
          label: StorageStore.fetchingSnapshots ? "fetching…" : "Fetch the list now"
          enabled_: !StorageStore.fetchingSnapshots
          disabledReason: "A fetch is already running."
          onClicked: StorageStore.fetchSnapshots()
        }
      }

      Text {
        width: parent.width
        visible: page.current !== "" && page.snaps.reachable === false
        text: page.snaps.reason || "This repository could not be reached."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
      Text {
        width: parent.width
        visible: StorageStore.snapshotsFetched === 0
        text: "No list has been fetched yet. Reading it is a network call that needs the repository password, so it is not on this window's refresh; a daily timer keeps it warm and the button above fetches it now."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
    }

    Row {
      width: parent.width
      spacing: Theme.padS
      visible: page.rows.length > 0

      Text {
        text: page.rows.length + " most recent snapshots in " + page.current
        color: Theme.subtext
        font.pointSize: Theme.fontS
      }
      Text {
        text: "·   newest first   ·   hover a row for its actions"
        color: Theme.off
        font.pointSize: Theme.fontS
      }
    }
  }

  ListView {
    id: list
    anchors.top: header.bottom
    anchors.topMargin: Theme.padS
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: page.rows
    spacing: 2

    delegate: Rectangle {
      id: row
      required property var modelData
      width: list.width
      height: idText.implicitHeight + Theme.padS * 1.8
      radius: Theme.radius - 3
      color: rowArea.containsMouse ? Theme.cardHi : Theme.card

      Row {
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: Theme.pad
        spacing: Theme.pad

        Text {
          id: idText
          text: row.modelData.short_id
          color: Theme.subtext
          font.pointSize: Theme.fontM
          font.family: "monospace"
          width: 80
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          text: StorageStore.fmtIso(row.modelData.time)
          color: Theme.text
          font.pointSize: Theme.fontM
          width: 150
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          text: (row.modelData.paths || []).join(", ")
          color: Theme.subtext
          font.pointSize: Theme.fontM
          elide: Text.ElideRight
          width: Math.max(0, list.width - 80 - 150 - Theme.pad * 4 - 260)
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Per-row actions on hover, not on every row. Three buttons times three hundred rows
      // is not a table, it is a wall (2026-08-17_style-guide.md).
      Row {
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: Theme.padS
        spacing: Theme.padS
        visible: rowArea.containsMouse

        // Opens a terminal rather than an output modal, because listing a snapshot needs
        // the repository password and a modal has nowhere to type one. Same door as every
        // other privileged action here.
        AButton {
          label: "What is in it"
          compact: true
          onClicked: StorageStore.term("sudo disk-manager ls " + page.current + " " + row.modelData.short_id + " | less")
        }
        AButton {
          label: "Browse"
          compact: true
          accent: true
          onClicked: StorageStore.browse(page.current)
        }
      }

      MouseArea {
        id: rowArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
      }
    }

    // Empty states say what the expected state is (2026-08-17_style-guide.md).
    Text {
      anchors.centerIn: parent
      width: parent.width * 0.7
      visible: page.rows.length === 0
      horizontalAlignment: Text.AlignHCenter
      text: {
        if (StorageStore.snapshotsFetched === 0)
          return "Fetch the list to see what is stored.";
        if (page.current === "")
          return "No repository selected.";
        if (page.snaps.reachable === false)
          return "This repository could not be reached.";
        return "This repository exists and is empty. That is the correct state for an archive whose disk has not been filled yet, and it is not a failure.";
      }
      color: Theme.subtext
      font.pointSize: Theme.fontM
      wrapMode: Text.WordWrap
    }
  }
}
