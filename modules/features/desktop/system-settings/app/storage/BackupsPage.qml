// Backups: one card per repository, showing whether the job ran, whether it worked, and
// when the cloud copy was last read back and verified.
//
// The verify row is the one that did not exist anywhere before. The monthly deep-verify
// timers have been running and their result was surfaced nowhere at all, which is the
// storage-health plan's row 2 and half of the reason it was written.
//
// A job that is declared but not scheduled - which is exactly what the archive repository
// is until the disk holds something - renders as "off" with an explanation, never as red.
import QtQuick
import qs
import qs.storage

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Text {
      width: parent.width
      visible: (StorageStore.repos || []).length === 0
      text: "No backup jobs are declared. That is a configuration state, not a failure of this page: nothing is scheduled, so nothing is being copied anywhere."
      color: Theme.warn
      font.pointSize: Theme.fontM
      wrapMode: Text.WordWrap
    }

    Repeater {
      model: StorageStore.repos || []

      delegate: Card {
        id: repoCard
        required property var modelData
        readonly property var vfy: modelData.verify || {}
        readonly property var snaps: StorageStore.snapshotsFor(modelData.name)

        width: col.width
        title: modelData.name + "  (restic → " + modelData.bucket + ")"
        info: "backups.repos"
        dotState: {
          if (!repoCard.modelData.scheduled)
            return "off";
          if (repoCard.modelData.result && repoCard.modelData.result !== "success" && repoCard.modelData.result !== "unknown")
            return "bad";
          if (!repoCard.modelData.last)
            return "warn";
          if ((Date.now() / 1000 - repoCard.modelData.last) > 172800)
            return "warn";
          return "ok";
        }

        KVRow {
          k: "Covers"
          v: (repoCard.modelData.paths || []).join(", ") || "nothing declared"
          mono: true
          wrap: true
        }

        KVRow {
          k: "Scheduled"
          v: repoCard.modelData.scheduled ? "yes" : "not yet"
          info: "backups.schedule"
          vColor: repoCard.modelData.scheduled ? Theme.good : Theme.subtext
        }

        Text {
          width: parent.width
          visible: !repoCard.modelData.scheduled
          text: "This job is declared but has no unit yet, which is correct while there is nothing to back up. restic fails a job whose source path is missing, so the job appears the moment its disk does."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.WordWrap
        }

        KVRow {
          visible: repoCard.modelData.scheduled
          k: "Last run"
          v: {
            if (repoCard.modelData.running)
              return "running now";
            if (!repoCard.modelData.last)
              return "never completed";
            return StorageStore.fmtWhen(repoCard.modelData.last) + "   (" + StorageStore.fmtDate(repoCard.modelData.last) + ")";
          }
          vColor: repoCard.modelData.running ? Theme.accent : repoCard.modelData.last ? Theme.text : Theme.warn
        }
        KVRow {
          visible: repoCard.modelData.scheduled
          k: "Result"
          v: repoCard.modelData.result === "success" ? "success" : repoCard.modelData.result === "unknown" ? "not run since boot" : repoCard.modelData.result
          vColor: repoCard.modelData.result === "success" ? Theme.good : repoCard.modelData.result === "unknown" ? Theme.subtext : Theme.error
        }
        KVRow {
          visible: repoCard.modelData.scheduled && repoCard.modelData.next
          k: "Next run"
          v: StorageStore.fmtDate(repoCard.modelData.next)
          vColor: Theme.subtext
        }

        // ---- retention -------------------------------------------------------------

        KVRow {
          k: "History"
          v: repoCard.modelData.pruned ? "aged out on a retention policy" : "kept forever, never pruned"
          info: "backups.retention"
          vColor: repoCard.modelData.pruned ? Theme.text : Theme.good
        }

        Text {
          width: parent.width
          visible: !repoCard.modelData.pruned
          text: "Nothing ever deletes from this repository. A file that was ever backed up stays recoverable even after the local original is gone and years have passed, which is what makes it an archive rather than a backup. Two things hold that up: an empty retention list, and a cloud key with no permission to delete. There is nothing behind them."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.WordWrap
        }

        // ---- verify ----------------------------------------------------------------

        KVRow {
          k: "Last deep verify"
          v: {
            if (repoCard.vfy.load !== "loaded")
              return "not scheduled";
            if (!repoCard.vfy.last)
              return "never run";
            return StorageStore.fmtWhen(repoCard.vfy.last) + "   ·   " + (repoCard.vfy.result === "success" ? "passed" : repoCard.vfy.result);
          }
          info: "backups.verify"
          vColor: repoCard.vfy.load !== "loaded" ? Theme.subtext : !repoCard.vfy.last ? Theme.warn : repoCard.vfy.result === "success" ? Theme.good : Theme.error
          wrap: true
        }

        // ---- what is actually in it -------------------------------------------------

        KVRow {
          k: "Contents"
          v: {
            if (!StorageStore.snapshotsFetched)
              return "no snapshot list fetched yet";
            if (!repoCard.snaps.reachable)
              return repoCard.snaps.reason || "could not reach the repository";
            return repoCard.snaps.count + " snapshots" + (repoCard.snaps.bytes ? "   ·   " + Theme.bytes(repoCard.snaps.bytes) + " stored" : "");
          }
          info: "snapshots.age"
          vColor: !StorageStore.snapshotsFetched ? Theme.subtext : repoCard.snaps.reachable ? Theme.text : Theme.warn
          wrap: true
        }

        Row {
          spacing: Theme.padS
          topPadding: Theme.padS

          AButton {
            label: "Back up now"
            accent: true
            enabled_: repoCard.modelData.scheduled && !repoCard.modelData.running
            disabledReason: repoCard.modelData.running ? "This backup is already running." : "This job has no unit yet, so there is nothing to start. It appears once its source disk holds something."
            onClicked: StorageStore.backupNow(repoCard.modelData.name)
          }
          AButton {
            label: "Verify now"
            enabled_: repoCard.vfy.load === "loaded"
            disabledReason: "No verify unit exists for this repository yet."
            onClicked: StorageStore.verifyNow(repoCard.modelData.name)
          }
          AButton {
            label: "Browse snapshots"
            enabled_: repoCard.modelData.scheduled
            disabledReason: "This repository does not exist yet, so there is nothing to browse."
            onClicked: StorageStore.browse(repoCard.modelData.name)
          }
          AButton {
            label: "Journal"
            onClicked: StorageStore.term("journalctl -u " + repoCard.modelData.unit + ".service -n 200 --no-pager | less")
          }
        }
      }
    }
  }
}
