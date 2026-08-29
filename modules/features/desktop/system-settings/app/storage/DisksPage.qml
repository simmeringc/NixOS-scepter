// Disks: one card per physical drive, with the drive's own health record and the
// filesystems living on it.
//
// The four counters get their own row each rather than being rolled into the verdict,
// because the verdict is the LATE warning and they are the early one. A drive that reads
// PASSED with a pending-sector count that has been climbing for a month is the exact case
// this page exists to make visible, and a single green dot would hide it.
//
// ATA and NVMe drives report different things, so the attribute rows differ per card. That
// is not a rendering accident: asking a solid state drive how many sectors it has
// reallocated returns nothing, and showing that nothing as a reassuring zero would be a
// false green of the worst kind.
import QtQuick
import qs
import qs.storage

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  function attrColor(n, warnAt) {
    if (n === null || n === undefined)
      return Theme.subtext;
    if (n > 0 && warnAt === 0)
      return Theme.error;
    return n > 0 ? Theme.warn : Theme.good;
  }

  function attrText(n) {
    return (n === null || n === undefined) ? "not reported" : String(n);
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Text {
      width: parent.width
      visible: (StorageStore.disks || []).length === 0
      text: StorageStore.collected > 0 ? "The collector ran but found no drives, which should be impossible on a machine you are reading this on. Check lsblk." : "No drive has been read yet. The collector fires two minutes after boot and then every fifteen minutes."
      color: Theme.warn
      font.pointSize: Theme.fontM
      wrapMode: Text.WordWrap
    }

    Repeater {
      model: StorageStore.disks || []

      delegate: Card {
        id: diskCard
        required property var modelData
        readonly property var s: modelData.smart || {}
        readonly property var a: s.attrs || {}
        readonly property bool nvme: s.kind === "nvme"
        readonly property var mounts: StorageStore.mountsOn(modelData.name)

        width: col.width
        title: modelData.model + "  (" + modelData.name + ")"
        info: "disks.model"
        dotState: {
          if (!s.available)
            return "off";
          if (s.verdict === "FAILED")
            return "bad";
          if ((a.reallocated || 0) > 0 || (a.offline_uncorrect || 0) > 0 || (a.media_errors || 0) > 0)
            return "bad";
          if ((a.pending || 0) > 0 || (a.reported_uncorrect || 0) > 0 || (a.critical_warning || 0) !== 0)
            return "warn";
          return "ok";
        }

        KVRow {
          k: "Capacity"
          v: Theme.bytes(diskCard.modelData.size) + "   ·   " + (diskCard.modelData.rotational ? "spinning" : "solid state") + (diskCard.modelData.bus ? "   ·   " + diskCard.modelData.bus.toUpperCase() : "")
        }
        KVRow {
          k: "Serial"
          v: diskCard.modelData.serial || "not reported"
          mono: true
        }

        // ---- the drive's own record ------------------------------------------------

        KVRow {
          k: "Health verdict"
          v: diskCard.s.asleep ? "asleep — not woken to check it" : !diskCard.s.available ? (diskCard.s.reason || "not collected") : diskCard.s.verdict
          info: "disks.smart"
          vColor: !diskCard.s.available ? Theme.subtext : diskCard.s.verdict === "PASSED" ? Theme.good : diskCard.s.verdict === "FAILED" ? Theme.error : Theme.warn
          wrap: true
        }
        KVRow {
          visible: diskCard.s.available === true
          k: "Temperature"
          v: Theme.temp(diskCard.s.temperature)
          vColor: (diskCard.s.temperature || 0) > 55 ? Theme.warn : Theme.text
        }
        KVRow {
          visible: diskCard.s.available === true
          k: "Powered on"
          v: Theme.duration(diskCard.s.power_on_hours) + (diskCard.s.power_cycles ? "   ·   " + diskCard.s.power_cycles + " power cycles" : "")
        }

        // ---- the counters ----------------------------------------------------------

        Text {
          visible: diskCard.s.available === true
          text: diskCard.nvme ? "Wear and errors" : "The four counters that matter"
          color: Theme.subtext
          font.pointSize: Theme.fontS
          topPadding: Theme.padS
        }

        // ATA: the numbered attribute table.
        KVRow {
          visible: diskCard.s.available === true && !diskCard.nvme
          k: "Pending sectors"
          v: flick.attrText(diskCard.a.pending)
          info: "disks.attrs"
          vColor: flick.attrColor(diskCard.a.pending, 1)
        }
        KVRow {
          visible: diskCard.s.available === true && !diskCard.nvme
          k: "Reallocated"
          v: flick.attrText(diskCard.a.reallocated)
          vColor: flick.attrColor(diskCard.a.reallocated, 0)
        }
        KVRow {
          visible: diskCard.s.available === true && !diskCard.nvme
          k: "Reported uncorrectable"
          v: flick.attrText(diskCard.a.reported_uncorrect)
          vColor: flick.attrColor(diskCard.a.reported_uncorrect, 1)
        }
        KVRow {
          visible: diskCard.s.available === true && !diskCard.nvme
          k: "Offline uncorrectable"
          v: flick.attrText(diskCard.a.offline_uncorrect)
          vColor: flick.attrColor(diskCard.a.offline_uncorrect, 0)
        }

        // NVMe: wear rather than sectors.
        KVRow {
          visible: diskCard.s.available === true && diskCard.nvme
          k: "Write life used"
          v: diskCard.a.percentage_used === undefined || diskCard.a.percentage_used === null ? "not reported" : diskCard.a.percentage_used + "%  of the drive's rated endurance"
          info: "disks.attrs"
          vColor: (diskCard.a.percentage_used || 0) >= 90 ? Theme.error : (diskCard.a.percentage_used || 0) >= 70 ? Theme.warn : Theme.good
        }
        KVRow {
          visible: diskCard.s.available === true && diskCard.nvme
          k: "Spare blocks left"
          v: diskCard.a.available_spare === undefined || diskCard.a.available_spare === null ? "not reported" : diskCard.a.available_spare + "%"
          vColor: (diskCard.a.available_spare === null || diskCard.a.available_spare === undefined) ? Theme.subtext : diskCard.a.available_spare < 20 ? Theme.error : Theme.good
        }
        KVRow {
          visible: diskCard.s.available === true && diskCard.nvme
          k: "Media errors"
          v: flick.attrText(diskCard.a.media_errors)
          vColor: flick.attrColor(diskCard.a.media_errors, 0)
        }
        KVRow {
          visible: diskCard.s.available === true && diskCard.nvme
          k: "Unsafe shutdowns"
          v: flick.attrText(diskCard.a.unsafe_shutdowns)
          vColor: Theme.subtext
        }

        // ---- self-test -------------------------------------------------------------

        KVRow {
          visible: diskCard.s.available === true
          k: "Last self-test"
          v: (diskCard.s.selftest || {}).status || "never tested"
          info: "disks.selftest"
          vColor: !(diskCard.s.selftest || {}).status ? Theme.warn : (diskCard.s.selftest.passed === false ? Theme.error : Theme.text)
          wrap: true
        }

        // ---- what lives on it ------------------------------------------------------

        Text {
          visible: diskCard.mounts.length > 0
          text: "Mounted from this drive"
          color: Theme.subtext
          font.pointSize: Theme.fontS
          topPadding: Theme.padS
        }
        Repeater {
          model: diskCard.mounts
          delegate: KVRow {
            required property var modelData
            k: modelData.mount
            v: Theme.bytes(modelData.used) + " of " + Theme.bytes(modelData.size) + " used   ·   " + Theme.bytes(modelData.avail) + " free   ·   " + modelData.fstype
            vColor: Theme.pctColor(modelData.used, modelData.size)
            wrap: true
          }
        }
        Text {
          visible: diskCard.mounts.length === 0
          text: "Nothing from this drive is mounted right now."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          topPadding: Theme.padS
        }

        Row {
          spacing: Theme.padS
          topPadding: Theme.padS

          AButton {
            label: "Short self-test"
            enabled_: diskCard.s.available === true
            disabledReason: "This drive has not reported SMART data, so there is nothing to ask it to test. " + (diskCard.s.reason || "")
            onClicked: StorageStore.selftest(diskCard.modelData.path, "short")
          }
          AButton {
            label: "Long self-test"
            enabled_: diskCard.s.available === true
            disabledReason: "This drive has not reported SMART data, so there is nothing to ask it to test."
            onClicked: StorageStore.selftest(diskCard.modelData.path, "long")
          }
          // Through the CLI and through a terminal, not an output modal wrapped around a
          // hand-built shell string. The record needs root, and a modal has nowhere to type
          // a password; the string version also misreported a missing smartctl as a
          // permissions problem.
          AButton {
            label: "Full report"
            onClicked: StorageStore.term("sudo disk-manager smart " + diskCard.modelData.path + " | less")
          }
        }
      }
    }
  }
}
