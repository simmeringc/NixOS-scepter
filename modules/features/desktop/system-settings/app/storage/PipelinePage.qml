// Pipeline: the whole backup workflow as one picture, then the declared settings of every
// stage. The flow card answers "what moves where, and when"; the settings cards answer
// "under exactly what policy", each read from the same generated config the timers run
// (see the sourcing rule in disk-manager.nix) so this page cannot drift from reality.
//
// One lane per repository, drawn source → restic → bucket. The lanes come from
// StorageStore.repos rather than being written out by hand, so a third disk would appear
// here the day its job is declared.
import QtQuick
import qs
import qs.storage

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  // A node in the flow: a titled box with up to two detail lines. Its natural height is
  // its content's; the lane row below levels all three nodes to the tallest, so a fixed
  // height never clips a line under a different font metric or scale.
  component FlowNode: Rectangle {
    property string head: ""
    property string line1: ""
    property string line2: ""
    implicitHeight: nodeCol.implicitHeight + Theme.padS * 2
    radius: Theme.radius - 2
    color: Theme.bg
    border.color: Theme.outline
    border.width: 1

    Column {
      id: nodeCol
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: Theme.padS
      spacing: 2
      Text {
        width: parent.width
        text: head
        color: Theme.text
        font.pointSize: Theme.fontM
        font.bold: true
        elide: Text.ElideRight
      }
      Text {
        width: parent.width
        text: line1
        color: Theme.subtext
        font.pointSize: Theme.fontS
        elide: Text.ElideRight
      }
      Text {
        width: parent.width
        text: line2
        color: Theme.subtext
        font.pointSize: Theme.fontS
        elide: Text.ElideRight
      }
    }
  }

  // The connector: a shaft, a chevron head drawn from two rectangles (typeset arrows land
  // wherever the font puts them, same reason InfoDot draws its glyph), a label above the
  // shaft and an optional one below.
  component FlowArrow: Item {
    property string label: ""
    property string sub: ""

    Rectangle {
      id: shaft
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: 3
      anchors.right: parent.right
      anchors.rightMargin: 8
      height: 2
      radius: 1
      color: Theme.outline
    }
    Item {
      anchors.right: parent.right
      anchors.rightMargin: 2
      anchors.verticalCenter: parent.verticalCenter
      width: 10
      height: 12
      Rectangle {
        width: 9
        height: 2
        radius: 1
        color: Theme.outline
        rotation: 45
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -3
      }
      Rectangle {
        width: 9
        height: 2
        radius: 1
        color: Theme.outline
        rotation: -45
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 3
      }
    }
    Text {
      anchors.bottom: shaft.top
      anchors.bottomMargin: 4
      anchors.horizontalCenter: shaft.horizontalCenter
      text: label
      color: Theme.text
      font.pointSize: Theme.fontS
      width: Math.min(implicitWidth, parent.width)
      elide: Text.ElideRight
    }
    Text {
      anchors.top: shaft.bottom
      anchors.topMargin: 4
      anchors.horizontalCenter: shaft.horizontalCenter
      text: sub
      color: Theme.subtext
      font.pointSize: Theme.fontS
      width: Math.min(implicitWidth, parent.width)
      elide: Text.ElideRight
    }
  }

  // "hourly" reads fine as is; a bare clock time is a daily job and says so; anything
  // else is an OnCalendar expression a person can still read.
  function cadence(s) {
    if (!s)
      return "unscheduled";
    if (/^\d\d?:\d\d$/.test(s))
      return "daily at " + s;
    return s;
  }

  function isVaultLane(r) {
    return (r.paths || []).indexOf(StorageStore.vault.mount) >= 0;
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "The pipeline"
      info: "pipeline.flow"
      constrain: false

      Text {
        width: parent.width
        visible: (StorageStore.repos || []).length === 0
        text: "No backup jobs are declared, so there is no flow to draw."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Repeater {
        model: StorageStore.repos || []
        delegate: Column {
          id: lane
          required property var modelData
          readonly property bool vaultLane: flick.isVaultLane(modelData)
          width: parent.width
          spacing: 4
          bottomPadding: Theme.padS

          Text {
            text: lane.modelData.name + (lane.vaultLane ? "  ·  the archive: finished files, kept forever" : "  ·  the working set: everything still changing")
            color: Theme.subtext
            font.pointSize: Theme.fontS
          }

          Row {
            width: parent.width
            spacing: 0

            readonly property real nodeW: Math.floor((width - arrowW * 2) / 3)
            readonly property real arrowW: 118
            // Level every piece of the lane to the tallest node, so the boxes read as one
            // row and the arrows center on it whatever the font metrics do to the text.
            readonly property real laneH: Math.max(srcNode.implicitHeight, jobNode.implicitHeight, bucketNode.implicitHeight)

            FlowNode {
              id: srcNode
              width: parent.nodeW
              height: parent.laneH
              head: lane.vaultLane ? "Vault  (" + StorageStore.vault.mount + ")" : "NVMe"
              line1: lane.vaultLane ? "LUKS2 + btrfs, scrubbed " + (StorageStore.conf.scrub_schedule || "monthly") : "ext4, unencrypted until the reinstall"
              line2: (lane.modelData.paths || []).join("  ")
            }
            FlowArrow {
              width: parent.arrowW
              height: parent.laneH
              label: flick.cadence(lane.modelData.schedule)
              sub: lane.modelData.running ? "running now" : (lane.modelData.last ? "ran " + StorageStore.fmtWhen(lane.modelData.last) : "never run")
            }
            FlowNode {
              id: jobNode
              width: parent.nodeW
              height: parent.laneH
              head: "restic  (" + lane.modelData.unit + ")"
              line1: lane.modelData.pruned ? "history: " + (lane.modelData.prune_opts || []).join("  ").replace(/--keep-within-/g, "") : "history: every snapshot, forever"
              line2: "encrypted on this machine first"
            }
            FlowArrow {
              width: parent.arrowW
              height: parent.laneH
              label: "upload only"
              sub: "verified " + (lane.modelData.verify_schedule ? "monthly" : "never")
            }
            FlowNode {
              id: bucketNode
              width: parent.nodeW
              height: parent.laneH
              head: lane.modelData.bucket
              line1: "Backblaze B2  ·  " + (StorageStore.conf.endpoint || "?")
              line2: lane.modelData.pruned ? "delete-less key  ·  90d lifecycle reaps prunes" : "delete-less key  ·  nothing ever hidden"
            }
          }
        }
      }

      Text {
        width: parent.width
        visible: (StorageStore.repos || []).length > 0
        text: "Restore flows the other way, always by hand: the Snapshots page mounts a repository read-only and hands it to the file manager."
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.WordWrap
      }
    }

    Repeater {
      model: StorageStore.repos || []
      delegate: Card {
        id: setCard
        required property var modelData
        width: col.width
        title: "Settings  (" + modelData.unit + ")"
        info: "pipeline.settings"
        dotState: modelData.scheduled ? "ok" : "off"

        KVRow {
          k: "Covers"
          v: (setCard.modelData.paths || []).join(", ")
          mono: true
          wrap: true
        }
        KVRow {
          k: "Schedule"
          v: flick.cadence(setCard.modelData.schedule) + (setCard.modelData.next ? "   ·   next " + StorageStore.fmtDate(setCard.modelData.next) : "")
        }
        KVRow {
          k: "Last run"
          v: setCard.modelData.running ? "running now" : (setCard.modelData.last ? StorageStore.fmtWhen(setCard.modelData.last) + "   ·   " + (setCard.modelData.result === "success" ? "success" : setCard.modelData.result) : "never completed")
          vColor: setCard.modelData.running ? Theme.accent : setCard.modelData.result === "success" ? Theme.good : Theme.text
        }
        KVRow {
          k: "Retention"
          v: setCard.modelData.pruned ? (setCard.modelData.prune_opts || []).join("   ") : "empty policy: no forget command is ever generated"
          info: "backups.retention"
          mono: setCard.modelData.pruned
          vColor: setCard.modelData.pruned ? Theme.text : Theme.good
          wrap: true
        }
        KVRow {
          k: "Deep verify"
          v: (setCard.modelData.verify_schedule || "not scheduled") + (setCard.modelData.verify_subset ? "   ·   re-downloads " + setCard.modelData.verify_subset + " of the repo" : "")
          info: "backups.verify"
        }
        KVRow {
          k: "Bucket"
          v: "s3:" + (StorageStore.conf.endpoint || "?") + "/" + setCard.modelData.bucket
          mono: true
          wrap: true
        }
        KVRow {
          k: "Bucket key"
          v: "scoped to this bucket only, no delete capability"
          info: "keys.model"
        }
        KVRow {
          k: "Lifecycle rule"
          v: setCard.modelData.pruned ? "90 days from hiding to deleting: prune hides, this reaps, and it is also the ransomware reaction window" : "same 90-day rule, inert here: nothing prunes and the key cannot delete, so nothing is ever hidden"
          wrap: true
        }
      }
    }

    Card {
      width: parent.width
      title: "The watchers  (smartd · btrfs scrub · restic check · disk-manager collect)"
      info: "pipeline.watchers"

      KVRow {
        k: "Drive self-tests"
        v: "short nightly at 02:00   ·   long surface read Saturdays at 03:00"
        info: "disks.selftest"
      }
      KVRow {
        k: "Vault scrub"
        v: (StorageStore.conf.scrub_schedule || "not configured") + ((StorageStore.vault.scrub || {}).ever_run ? "   ·   last: " + (StorageStore.vault.scrub.state || "?") + (StorageStore.vault.scrub.started ? ", started " + StorageStore.vault.scrub.started : "") : "   ·   never run yet")
        info: "vault.scrub"
        wrap: true
      }
      KVRow {
        k: "Deep verify"
        v: (StorageStore.repos || []).map(r => r.name + ": " + (r.verify_schedule || "unscheduled")).join("   ·   ") || "no repositories"
        info: "backups.verify"
        wrap: true
      }
      KVRow {
        k: "Health collector"
        v: "every " + (StorageStore.conf.collect_interval || "15min") + ", as root, into /run/disk-manager/health.json"
        info: "overview.collector"
      }
      KVRow {
        k: "Snapshot list"
        v: (StorageStore.conf.snapshots_schedule || "daily") + (StorageStore.snapshotsFetched > 0 ? "   ·   fetched " + StorageStore.fmtWhen(StorageStore.snapshotsFetched) : "   ·   never fetched")
        info: "snapshots.age"
      }
    }
  }
}
