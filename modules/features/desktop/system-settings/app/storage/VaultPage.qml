// Vault: the encrypted archive disk. Three questions with three different answers - is it
// unlocked, is it mounted, and did the last scrub find anything - and the actions that move
// between those states.
//
// The rule this page follows most carefully is that a feature which is switched off must
// read as "off", never as an error. This disk is meant to be unpluggable and it spends most
// of its life asleep behind an automount, so "not mounted" is a resting state and not a
// failure. The one thing that IS rendered as a warning is a filesystem that has never been
// scrubbed, because zero errors from a check that never ran is exactly the false green the
// dots exist to prevent.
import QtQuick
import qs
import qs.storage

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var v: StorageStore.vault
  readonly property var sc: (StorageStore.vault || {}).scrub || {}
  readonly property var use: StorageStore.usageFor((StorageStore.vault || {}).mount || "")

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      visible: !flick.v.configured
      title: "No encrypted disk is configured"
      dotState: "off"
      info: "vault.encryption"

      Text {
        width: parent.width
        text: flick.v.reason || "my.services.mediaVault.enable is off, so there is nothing for this page to show. This is a normal state, not a fault."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
    }

    Card {
      width: parent.width
      visible: flick.v.configured === true
      title: "Encryption (LUKS2)"
      dotState: flick.v.mounted ? "ok" : "off"
      info: "vault.encryption"

      KVRow {
        k: "State"
        v: flick.v.mounted ? "unlocked and mounted" : flick.v.unlocked ? "unlocked, not mounted" : "locked"
        info: "vault.unlock"
        vColor: flick.v.mounted ? Theme.good : Theme.subtext
      }
      KVRow {
        k: "Mounted at"
        v: flick.v.mount || "?"
        mono: true
      }
      KVRow {
        k: "Cipher"
        v: flick.v.cipher ? flick.v.cipher + (flick.v.keysize ? "   ·   " + flick.v.keysize + "-bit key" : "") : (flick.v.unlocked ? "not collected yet" : "the disk is locked, so this cannot be read")
        vColor: Theme.subtext
      }
      KVRow {
        k: "Container"
        v: flick.v.luks_uuid || "?"
        mono: true
        wrap: true
      }
      KVRow {
        k: "On drive"
        v: flick.v.disk ? "/dev/" + flick.v.disk : "not resolved"
        vColor: Theme.subtext
      }

      Text {
        width: parent.width
        text: "Windows cannot read this disk at all. Not restricted, not permissioned: no driver for this format exists on that side of the dual boot. That is the whole reason it is encrypted, and it is why an accidental \"initialize disk\" over there is still the one thing encryption does not protect against."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Unlock and mount"
          accent: true
          enabled_: flick.v.mounted !== true
          disabledReason: "Already unlocked and mounted at " + (flick.v.mount || "the mount point") + "."
          onClicked: StorageStore.unlockVault()
        }
        AButton {
          label: "Lock"
          danger: true
          enabled_: flick.v.unlocked === true
          disabledReason: "Already locked. There is nothing open to close."
          onClicked: StorageStore.lockVault()
        }
        AButton {
          label: "Open in Dolphin"
          enabled_: flick.v.mounted === true
          disabledReason: "The disk is not mounted. Unlock it first."
          onClicked: StorageStore.openIn(flick.v.mount)
        }
      }
    }

    Card {
      width: parent.width
      visible: flick.v.configured === true
      title: "Space"
      info: "disks.usage"

      KVRow {
        k: "Used"
        v: flick.use.size ? Theme.bytes(flick.use.used) + " of " + Theme.bytes(flick.use.size) + "   (" + Math.round(flick.use.used / flick.use.size * 100) + "%)" : (flick.v.mounted ? "not reported" : "the disk is not mounted")
        vColor: flick.use.size ? Theme.pctColor(flick.use.used, flick.use.size) : Theme.subtext
      }
      KVRow {
        k: "Free"
        v: flick.use.size ? Theme.bytes(flick.use.avail) : "—"
      }
      KVRow {
        k: "Filesystem"
        v: flick.use.fstype || "btrfs"
        vColor: Theme.subtext
      }
    }

    Card {
      width: parent.width
      visible: flick.v.configured === true
      title: "Integrity (btrfs scrub)"
      dotState: StorageStore.health("vault")
      info: "vault.scrub"

      KVRow {
        k: "Last scrub"
        v: {
          if (flick.sc.available !== true)
            return flick.sc.reason || "not collected yet";
          if (flick.sc.ever_run === false)
            return "never";
          return (flick.sc.state || "?") + (flick.sc.started ? "   ·   started " + flick.sc.started : "");
        }
        vColor: flick.sc.ever_run === false ? Theme.warn : Theme.text
        wrap: true
      }
      KVRow {
        visible: flick.sc.ever_run === true
        k: "Took"
        v: flick.sc.duration || "?"
      }
      KVRow {
        visible: flick.sc.ever_run === true
        k: "Errors corrected"
        v: String(flick.sc.corrected || 0)
        vColor: (flick.sc.corrected || 0) > 0 ? Theme.warn : Theme.good
      }
      KVRow {
        visible: flick.sc.ever_run === true
        k: "Errors it could not fix"
        v: String(flick.sc.uncorrectable || 0)
        vColor: (flick.sc.uncorrectable || 0) > 0 ? Theme.error : Theme.good
      }

      Text {
        width: parent.width
        visible: flick.sc.ever_run === true && (flick.sc.uncorrectable || 0) > 0
        text: "This is the case the design was built for. The scrub has named files it cannot repair, because a single disk can detect damage but not heal it. Restore those specific files from the cloud copy on the Snapshots page; the scrub's log names them."
        color: Theme.error
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
      Text {
        width: parent.width
        visible: flick.sc.ever_run === false
        text: "A scrub that has never run tells you nothing. It is scheduled monthly, so this clears itself; the button below is for when you want the answer today."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
      Text {
        width: parent.width
        visible: flick.sc.ever_run === true && (flick.sc.errors || 0) === 0
        text: "A scrub that finds nothing is the report. That is what this row saying zero means: every block on the disk was read and matched its checksum."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Scrub now"
          enabled_: flick.v.mounted === true
          disabledReason: "The disk is not mounted, so there is nothing to read. Unlock it first."
          onClicked: StorageStore.scrubNow()
        }
        AButton {
          label: "Live scrub status"
          enabled_: flick.v.mounted === true
          disabledReason: "The disk is not mounted."
          onClicked: StorageStore.runOutput(["sh", "-c", "btrfs scrub status -R " + flick.v.mount + " 2>&1 || echo 'needs root: sudo btrfs scrub status -R " + flick.v.mount + "'"], "Scrub status", "The raw counters, including a scrub that is running right now")
        }
      }
    }

    Card {
      width: parent.width
      visible: flick.v.configured === true
      title: "The header backup"
      dotState: "off"
      info: "vault.header"

      Text {
        width: parent.width
        text: "A few megabytes at the start of this disk hold its key slots. Lose them and four terabytes are gone permanently, whatever the passphrase was. A copy was taken before any data existed on the disk.\n\nThis app does not check whether that copy still exists, and deliberately does not: the copy is only useful somewhere that is not this machine, and a green light here would be claiming to know something it cannot see."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
    }
  }
}
