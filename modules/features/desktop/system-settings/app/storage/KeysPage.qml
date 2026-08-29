// Keys: every piece of key material the storage stack depends on - where each one lives,
// whether it is still there, what it protects, and what a roll takes. NOTHING SECRET IS
// EVER SHOWN OR READ: the collector stats the files (present, owner, mode, mtime) and this
// page renders those stats beside prose that lives here, not in config.
//
// The inventory below is the page's own copy, joined to the collector's stat results by
// id. Two of the entries have no file on this machine at all (the vault passphrase, the
// B2 master key): they exist only in Bitwarden, and the honest rendering is "nothing here
// to check" rather than a green dot nothing verified (style-guide.md).
import QtQuick
import qs
import qs.storage

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  // What each key IS. `id` joins to StorageStore.keyFile(id) for the stat; `vault: true`
  // marks the Bitwarden-resident ones. `mtimeLabel` names what the file's timestamp
  // actually means, because it differs: the sops-managed files are rewritten at every
  // switch, so their mtime is "written at the last activation", not "rotated".
  readonly property var inventory: [
    {
      id: "age",
      title: "Age key  (sops-nix)",
      info: "keys.model",
      protects: "Everything below it. This one file decrypts secrets.yaml in the repo, and out of that come the repository password, both bucket keys and the vault keyfile. It is the root of the machine side.",
      copy: "Bitwarden, made when the key was generated. Until the NVMe is encrypted (Phase 3), possession of this disk is possession of this key.",
      roll: "Generate a new key (age-keygen), add its public half to .sops.yaml, re-encrypt with sops updatekeys, switch, then replace the Bitwarden copy and destroy the old file. Nothing outside this machine and Bitwarden ever held it.",
      mtimeLabel: "on disk since"
    },
    {
      id: "restic-password",
      title: "Repository password  (restic)",
      info: "keys.roll",
      protects: "Both repositories share it: it is the client-side encryption. Whoever holds it plus a bucket key can read every backup; whoever loses it cannot read them either, even with the buckets intact.",
      copy: "NOWHERE YET, and that is the open item on this page: it exists only inside sops on this machine. It belongs in Bitwarden - if this machine and the age key die together, the backups are ciphertext.",
      copyMissing: true,
      roll: "restic supports several keys on one repo, so the roll is safe: add a key with the new password (restic key add) on each repository, update the sops secret, switch, then remove the old key (restic key remove). Old snapshots stay readable; the old password stops working.",
      mtimeLabel: "written at the last switch"
    },
    {
      id: "b2-ssd1",
      title: "Bucket key  (simmeringc-ssd1)",
      info: "keys.model",
      protects: "Upload and read for the working-set bucket, nothing else: scoped to the one bucket, no delete capability. A leak reaches one repository and cannot destroy even that one.",
      copy: "None needed: it is re-mintable from the master key in minutes.",
      roll: "Mint a replacement with the b2v4 CLI, never the web console - the console's Read and Write preset includes deleteFiles, which silently voids the delete-less design. Update the sops env file, switch, delete the old key at Backblaze. Needs the master key once.",
      mtimeLabel: "written at the last switch"
    },
    {
      id: "b2-hdd1",
      title: "Bucket key  (simmeringc-hdd1)",
      info: "keys.model",
      protects: "Upload and read for the archive bucket. Its missing delete capability is one of the TWO things keeping the archive append-only; the other is the empty retention policy. There is nothing behind those two.",
      copy: "None needed: re-mintable from the master key.",
      roll: "Same as the other bucket key: b2v4 CLI with the exact capability set, update sops, switch, delete the old key. Check the new key cannot delete before retiring the old one - that property is load-bearing here.",
      mtimeLabel: "written at the last switch"
    },
    {
      id: "b2-master",
      title: "Master key  (Backblaze account)",
      info: "keys.roll",
      vault: true,
      protects: "The whole B2 account: it can mint and delete keys, change lifecycle rules, and empty buckets. It is deliberately kept OFF this machine; the scoped keys above are what this machine holds instead.",
      copy: "Bitwarden only. It was pasted through the clipboard once during setup, which put it in the local clipboard history database - that is why its rotation is on the key-rotation exercise list.",
      roll: "Generate a new master application key in the Backblaze console and update Bitwarden. Nothing on this machine references it, so nothing here needs to change - which is exactly the design."
    },
    {
      id: "luks-keyfile",
      title: "Vault keyfile  (LUKS slot 1)",
      info: "keys.model",
      protects: "Hands-free unlock of the archive disk: crypttab points at this file, so the vault opens on first touch with nobody typing. It only exists decrypted under /run while the machine is up.",
      copy: "None, on purpose: it is random bytes stored in sops, so the age key regenerates access to it. The passphrase below is the independent way in.",
      roll: "Generate new random bytes, add them to the header (cryptsetup luksAddKey), replace the sops secret, switch, kill the old slot (luksKillSlot) - then RE-MAKE THE HEADER BACKUP, because the old image still carries the old slot.",
      mtimeLabel: "written at the last switch"
    },
    {
      id: "luks-passphrase",
      title: "Vault passphrase  (LUKS slot 0)",
      info: "keys.roll",
      vault: true,
      protects: "The independent door into the archive disk: it opens the vault on any Linux machine over a cable, with none of this machine's secrets. It is what survives this machine dying with the disk intact.",
      copy: "Bitwarden only. It is deliberately never typed here in normal use.",
      roll: "cryptsetup luksChangeKey with the old and new passphrase, update Bitwarden, re-make the header backup. Same warning as the keyfile: an old header image keeps the old passphrase working."
    },
    {
      id: "luks-header",
      title: "Header backup  (cryptsetup luksHeaderBackup)",
      info: "keys.roll",
      protects: "Not a key: a copy of the few megabytes holding the key slots. If those sectors are ever corrupted - an accidental initialize from the other OS is the realistic case - this file is the only thing standing between the vault and permanent loss.",
      copy: "NO OFF-MACHINE COPY YET, which is the other open item here: a header backup on the same machine as the disk survives the wrong disasters. It is useless without a passphrase, so it is safe to keep anywhere.",
      copyMissing: true,
      roll: "Re-make it (cryptsetup luksHeaderBackup) after ANY slot change, and update the dated filename in the config. Know its limit: killing a slot does not revoke an old image - truly re-keying the data is a full cryptsetup reencrypt, hours on 4 TB.",
      mtimeLabel: "made"
    }
  ]

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "How the keys nest"
      info: "keys.model"
      dotState: StorageStore.health("keys")

      Text {
        width: parent.width
        text: "Two roots hold everything. On this machine, the age key: it decrypts the secrets file, and every working key below comes out of that. Off this machine, Bitwarden: it holds what must survive this machine dying - the age key's copy, the vault passphrase, the cloud master key.\n\nEvery working secret stays root-only and none is ever shown here; this page only checks that each file is where it should be."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
      KVRow {
        k: "Open items"
        v: "the repository password has no Bitwarden copy · the header backup has no off-machine copy · the master key's rotation is owed"
        vColor: Theme.warn
        info: "keys.roll"
        wrap: true
      }
    }

    Repeater {
      model: flick.inventory
      delegate: Card {
        id: keyCard
        required property var modelData
        readonly property var st: StorageStore.keyFile(modelData.id)

        width: col.width
        title: modelData.title
        info: modelData.info
        dotState: modelData.vault ? "off" : (keyCard.st.present === true ? "ok" : keyCard.st.present === false ? "warn" : "off")

        KVRow {
          k: keyCard.modelData.vault ? "Held in" : "Lives at"
          v: keyCard.modelData.vault ? "Bitwarden - nothing on this machine to check" : (keyCard.st.file || "not declared in the config")
          mono: !keyCard.modelData.vault
          wrap: true
        }
        KVRow {
          visible: !keyCard.modelData.vault
          k: "Status"
          v: {
            if (keyCard.st.present === true)
              return "present   ·   " + (keyCard.st.owner || "?") + " " + (keyCard.st.mode || "") + (keyCard.st.mtime ? "   ·   " + keyCard.modelData.mtimeLabel + " " + StorageStore.fmtDate(keyCard.st.mtime) : "");
            if (keyCard.st.present === false)
              return "MISSING: the file is not there";
            return keyCard.st.reason || "not checked yet; the collector runs every 15 minutes";
          }
          vColor: keyCard.st.present === true ? Theme.good : keyCard.st.present === false ? Theme.error : Theme.subtext
          wrap: true
        }
        KVRow {
          k: "Protects"
          v: keyCard.modelData.protects
          wrap: true
        }
        KVRow {
          k: "Off-machine copy"
          v: keyCard.modelData.copy
          vColor: keyCard.modelData.copyMissing ? Theme.warn : Theme.text
          wrap: true
        }
        KVRow {
          k: "To roll"
          v: keyCard.modelData.roll
          wrap: true
        }
      }
    }
  }
}
