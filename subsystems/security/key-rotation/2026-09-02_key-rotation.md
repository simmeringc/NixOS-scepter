# 2026-09-02_key-rotation.md: rolling every key this machine holds, as one command

_Living document, first written 2026-09-02, the day every credential on this machine was
rolled twice: once by hand, one step at a time, and then again with the tool that the
first pass produced. Update in place. The tool is `rotate-keys`
(`modules/features/security/key-rotation/`); this file is why it does what it does, in
what order, and what it must never do._

## The inventory

Eight things, and the difference between them matters more than their names:

| | What it is | What it opens | Where it lives |
|---|---|---|---|
| age key | the one key to `secrets/secrets.yaml` | items 3, 5, 6 | `~/.config/sops/age/keys.txt`, Bitwarden |
| LUKS header backup | not a key; a copy of the vault's lock mechanism | nothing without item 4 | Bitwarden only (written to home, stamped, for attaching) |
| vault keyfile | the machine's own key to the vault, for unattended boot | the vault | encrypted in `secrets.yaml` |
| vault passphrase | the human key to the vault | the vault | Bitwarden |
| restic repository password | encrypts every backup snapshot | both B2 repositories | encrypted in `secrets.yaml` |
| B2 bucket keys (two) | authorize restic to talk to each bucket; decrypt nothing | one bucket each | encrypted in `secrets.yaml`, Backblaze |
| B2 master application key | the account's root key | everything in the account | Bitwarden, Backblaze |
| Backblaze account login | email, password, second factor | the console | Bitwarden |

The last two are rolled in the Backblaze console; everything else is rolled by the tool.

## The one rule

**No value ever reaches a screen, a transcript, or an editor with a model attached.** The
tool writes each value into `~/rotation-<date>.txt` (mode 600) the instant it exists,
prints only labels, and takes the four values it needs typed (the current B2 master key,
then the new one) with hidden input. The file is a staging area: it is pasted into the
Bitwarden note and shredded. Open it with `nano` or GNOME Text Editor, nothing else.

The rule exists because both failure modes happened on the day it was written. An old
Bitwarden note containing the live vault passphrase was pasted into an agent conversation,
and the staging file was opened in Zed while its edit prediction was on, which sends the
text around the cursor to a server as you type. Each one forced a full re-roll. Zed's AI
is now off in the config and Zed itself is gone; the rule is what stops the next editor.

## The order, and why

1. **Age key first.** Everything after it is then encrypted only to the new one. The old
   ciphertext stays in git history forever, which is why the *values* under it are all
   rolled next: after that, the history opens nothing that still exists.
2. **Restic password.** `restic key add` puts the new password on both repositories, the
   old key is removed once the new one is proven to open them. The password is generated,
   not typed; nothing to mistype.
3. **B2 bucket keys, then the master key.** The bucket keys must be minted by the CLI, not
   the console: the console's presets include delete, which voids the delete-less design.
   The CLI needs the master key once; the tool asks for it hidden, mints, verifies with
   restic, deletes the old bucket keys, clears the CLI's stored state, and then tells you
   to regenerate the master key in the console, which kills the one it just used.
4. **Vault passphrase.** Added by the *current keyfile*, not by the old passphrase
   (`luksAddKey --key-file /run/secrets/vault/keyfile`). So the old passphrase is never
   needed, and losing it cannot stop the run. Generated, recorded before the drive is
   touched.
5. **Vault keyfile.** A new value into `secrets.yaml`, a switch to materialise it, added to
   the drive by the new passphrase, then every slot that is neither the new passphrase nor
   the new keyfile is retired, only after both are verified. The vault is closed and
   re-opened through the system's own unlock unit as the proof.
6. **Header backup.** A fresh one, stamped, in the home directory for the Bitwarden
   attachment, and every other copy destroyed, because a header backup carries the
   keyslots: an old one restores old keys, and every copy is one more key.
7. **Verify, then commit.** Isolated decrypt tests (an empty `XDG_CONFIG_HOME`, so sops
   cannot quietly use the default key file), one restic key per repository, two slots in
   the header, the vault mounted. Only then is the old age key shredded and the
   re-encrypted secrets committed. Push separately, because GitHub is usually signed out.

## What the first pass taught, each now built into the tool

- **A credential is recorded the instant it is set.** The passphrase was changed by hand
  with `luksChangeKey`, deliberately not recorded "until the end", and was lost. It was
  recovered because the drive still had its other key (the old keyfile, rebuilt from the
  committed secrets with the original age key). The tool never asks a human to invent a
  vault secret, and never has a window where a secret exists only in someone's head.
- **Closing a drive by hand confuses systemd.** `cryptsetup close` leaves the unlock unit
  "active", so the next mount finds no device. The tool restarts the unit instead.
- **The in-memory volume key is not extractable here.** With the kernel keyring in use,
  `dmsetup table --showkeys` shows a keyring reference, not the key. Recovery goes through
  a surviving slot, never through memory.
- **`sops` loads the default key file as well as `SOPS_AGE_KEY_FILE`.** A "does the old key
  still work" test is meaningless unless the default is out of reach; hence the empty
  config home.
- **The web console's key presets are wrong for this design**, and `b2 key create` needs
  the master key; the tool handles it once and clears it.

## Running it

```sh
rotate-keys          # everything, S1 to S7
rotate-keys S4       # resume from the vault passphrase after a failure; asks nothing extra
```

It ends with the four things it cannot do: paste the file into Bitwarden, replace the
header attachment there, shred the file, delete the clipboard history database. Then push.

## State

- **2026-09-02**: rolled by hand once (all eight), and again with `rotate-keys` after the
  Zed exposure. Current header backup `luks-header-hdd-1_<date>.img`, slots 2 and 3 only.
