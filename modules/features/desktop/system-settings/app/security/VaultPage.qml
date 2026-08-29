// Vault: the secrets backbone and the backup layer. Backups are the layer that
// actually answers ransomware, and they are still waiting on credentials.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var sec: (SecurityStore.overview || {}).secrets || {}
  readonly property var bak: (SecurityStore.overview || {}).backups || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Secrets (sops-nix)"
      dotState: SecurityStore.health("vault")
      info: "vault.secrets"

      KVRow {
        k: "Backbone"
        v: sec.sops_enabled ? "enabled" : "disabled"
      }
      KVRow {
        k: "Decryption key"
        v: sec.age_key_present ? "present, backed up in your password manager" : "missing, restore it from your password manager"
        vColor: sec.age_key_present ? Theme.good : Theme.error
      }
      KVRow {
        k: "Decrypted at boot"
        v: sec.secrets_mounted ? "yes" : "no"
        vColor: sec.secrets_mounted ? Theme.good : Theme.error
      }
    }

    Card {
      width: parent.width
      title: "Backups (restic)"
      info: "vault.backups"

      Repeater {
        model: bak.restic || []
        delegate: KVRow {
          required property var modelData
          k: modelData.unit.replace("restic-backups-", "").replace(".timer", "")
          v: modelData.load === "not-found" ? "not scheduled yet" : ("last run " + SecurityStore.fmtWhen(modelData.last))
          vColor: modelData.load === "not-found" ? Theme.warn : Theme.text
        }
      }
      // No dashboard row and no dashboard button. Backrest is gone: it
      // was the only reason the restic repo password had to be readable by the user
      // account, and it could not report on the disks anyway (btrfs checksums, SMART and
      // dm-crypt are outside restic's model). Restoring is `restic restore` or
      // `restic mount`, and this page is the monitoring half. See
      // subsystems/storage/2026-08-16_storage-health-plan.md.
      Text {
        text: "The cloud copy is live: everything on the SSD is snapshotted hourly and kept for 90 days. The media library row stays unscheduled until the vault drive is set up. To browse or restore a snapshot, use 'restic mount' from a terminal."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
    }
  }
}
