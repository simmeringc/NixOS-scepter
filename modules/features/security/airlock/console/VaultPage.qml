// Vault: the secrets backbone and the backup layer. Backups are the layer that
// actually answers ransomware, and they are still waiting on credentials.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var sec: (Store.overview || {}).secrets || {}
  readonly property var bak: (Store.overview || {}).backups || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Secrets (sops-nix)"
      dotState: Store.health("vault")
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
          v: modelData.load === "not-found" ? "not scheduled yet" : ("last run " + Store.fmtWhen(modelData.last))
          vColor: modelData.load === "not-found" ? Theme.warn : Theme.text
        }
      }
      KVRow {
        k: "Dashboard"
        v: (bak.backrest || {}).load === "not-found" ? "not installed" : ((bak.backrest || {}).active || "unknown")
      }
      KVRow {
        k: "Cloud media"
        v: (bak.rclone_media || {}).load === "not-found" ? "not mounted yet" : ((bak.rclone_media || {}).active || "unknown")
      }

      Text {
        text: "This layer is written and wired but switched off, waiting on cloud credentials. Create the storage buckets, add the credentials to the encrypted secrets file, then turn the two toggles on."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }

      AButton {
        label: "Open the dashboard (Backrest)"
        enabled_: (bak.backrest || {}).load !== "not-found"
        disabledReason: "The backup dashboard is not installed yet. It arrives with the rest of the backup layer once credentials exist."
        onClicked: Store.detach(["xdg-open", "http://localhost:9898"])
      }
    }
  }
}
