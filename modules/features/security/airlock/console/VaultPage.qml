// Vault: the adjacent secrets + backup layer. Sops is the live backbone; restic and
// rclone are scaffolded until the B2 credentials land (their units read as absent
// here, which is the honest state, not an error).
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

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

      KVRow {
        k: "Backbone"
        v: sec.sops_enabled ? "enabled" : "disabled"
      }
      KVRow {
        k: "Age key"
        v: sec.age_key_present ? "present (backed up in Bitwarden)" : "MISSING — restore from Bitwarden"
        vColor: sec.age_key_present ? Theme.good : Theme.error
      }
      KVRow {
        k: "/run/secrets"
        v: sec.secrets_mounted ? "mounted" : "not mounted"
        vColor: sec.secrets_mounted ? Theme.good : Theme.error
      }
    }

    Card {
      width: parent.width
      title: "Backups (restic → B2)"

      Repeater {
        model: bak.restic || []
        delegate: KVRow {
          required property var modelData
          k: modelData.unit
          v: (modelData.last && modelData.last !== "" && modelData.last !== "n/a") ? ("last " + modelData.last) : "scaffolded off (awaiting B2 credentials)"
          vColor: (modelData.last && modelData.last !== "" && modelData.last !== "n/a") ? Theme.text : Theme.warn
        }
      }
      KVRow {
        k: "Backrest dashboard"
        v: (bak.backrest || {}).load === "not-found" ? "absent" : ((bak.backrest || {}).active || "?")
      }
      KVRow {
        k: "Cloud media mount"
        v: (bak.rclone_media || {}).load === "not-found" ? "scaffolded off" : ((bak.rclone_media || {}).active || "?")
      }
      Row {
        spacing: Theme.padS
        AButton {
          label: "Open Backrest"
          enabled_: (bak.backrest || {}).load !== "not-found"
          onClicked: Store.detach(["xdg-open", "http://localhost:9898"])
        }
      }
      Text {
        text: "Next step for this layer lives in the backup plan: create the B2 buckets, paste credentials into secrets/secrets.yaml, flip the two toggles."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
    }
  }
}
