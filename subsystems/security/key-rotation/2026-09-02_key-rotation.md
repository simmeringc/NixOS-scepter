# 2026-09-02_key-rotation.md: rolling every key this machine holds, as one command

_Living document, first written 2026-09-02, the day every credential on this machine was
rolled twice: once by hand, one step at a time, and then again with the tool that the
first pass produced. Update in place. The tool is `rotate-keys`
(`modules/features/security/key-rotation/`); this file is why it does what it does, in
what order, and what it must never do._

## The inventory

Eight things since 2026-09-15, when B2 was drained and the three Backblaze credentials
stopped guarding anything (twelve from 2026-09-04, eleven from 2026-09-03, eight until the
root SSD was encrypted), and the difference
between them matters more than their names:

| | What it is | What it opens | Where it lives |
|---|---|---|---|
| age key | the one key to `secrets/secrets.yaml` | items 3, 5, 6 | `~/.config/sops/age/keys.txt`, Bitwarden |
| LUKS header backup | not a key; a copy of the vault's lock mechanism | nothing without item 4 | Bitwarden by rule (written to home, stamped, for attaching); since 2026-09-03 `nixos-files/drive-boot-keys/` on the HDD and the T7 instead, the recorded exception under step 6 |
| vault keyfile | the machine's own key to the vault, for unattended boot | the vault | encrypted in `secrets.yaml` |
| vault passphrase | the human key to the vault | the vault | Bitwarden |
| ~~restic repository password~~ **RETIRED 2026-09-15** | encrypted every backup snapshot | nothing: both repositories were deleted with the buckets | still in `secrets.yaml`, now dead weight |
| ~~B2 bucket keys (two)~~ **DELETED 2026-09-15** | authorized restic against each bucket | nothing; the keys themselves are gone from Backblaze | ciphertext still in `secrets.yaml`, now dead weight |
| ~~B2 master application key~~ **RETIRED 2026-09-15** | the account's root key | an account holding zero buckets and zero keys | Bitwarden, Backblaze, until the account is closed |
| ~~Backblaze account login~~ **RETIRING** | email, password, second factor | the console, for the one remaining job of closing the account | Bitwarden |
| root SSD passphrase | the human key to the encrypted root; typed at every boot until TPM2 unlock went live on 2026-09-03, the fallback at the prompt since | the root SSD | Bitwarden |
| root SSD header backup | not a key; a copy of the root's lock mechanism | nothing without the passphrase | Bitwarden by rule, attached beside the vault's; since 2026-09-03 `nixos-files/drive-boot-keys/` on the HDD and the T7 instead, the recorded exception under step 6 |
| Secure Boot signing keys (`/var/lib/sbctl`, since Part 7 of the reinstall runbook ran on 2026-09-03) | the keys the firmware trusts; every generation is signed with them | nothing directly; without them a reinstall cannot produce a bootable signed image until the firmware is put back in Setup Mode | this machine, root-only, plus a tar in Bitwarden (or the drives' `drive-boot-keys/` while uploads are broken). Not rolled by the tool yet: a roll means re-enrolling the firmware |

| T7 vault passphrase and recovery key (since 2026-09-04, `../../storage/2026-09-04_t7-lock.md`) | the human key to the T7's Cryptomator vault, and the word list that rebuilds its master key | the T7 copy of everything | Bitwarden, one item holding both; nowhere on disk |

The T7 vault's passphrase is rolled in the Cryptomator
app (change password, then a new recovery key); everything else is rolled by the tool.

**Amended 2026-09-15: the Backblaze half of this inventory is history, and the tool is
broken until it is cut out.** B2 was drained, both buckets and both scoped keys deleted,
and the account is to be closed in the console
(`../../storage/2026-08-08_backup-encryption-plan.md`, the 2026-09-15 amendment). The four
struck rows above are left in the table rather than deleted because `rotate-keys` still
has code for all four, and a reader needs to see why that code now does nothing.

**The drain broke `rotate-keys` on every invocation, not just its B2 steps, and the fix
gates rather than deletes.** S7 is the verify step, it always runs whatever range is asked
for, and its loop over `$B2_REPOS` was not gated: it ran `restic key list` against both
buckets and demanded exactly one key back from each. With the buckets gone both came back
`0`, `ok` went to `0`, and the run exited 1 with "verification FAILED; nothing committed"
— after having already rolled whatever it was asked to roll. That is the shape worth
naming: **the credentials change on the disks, and then nothing is committed to
`secrets.yaml`.** `rotate-keys root` was broken this way despite never touching B2, and
the root SSD passphrase is the one credential here with no second key behind it.

This is the same bug that was already fixed once in the same function. S7's header checks
are gated on `vault_due S6` / `root_due S6`, and the comment there says why: a partial run
"used to fail here on their absence and commit nothing." The B2 check was the one that
never got that treatment, because until 2026-09-15 its subject always existed.

**Fixed by gating, so the B2 steps stay in place for a reactivation.**
`key-rotation.nix` now exports an empty `B2_REPOS` whenever
`my.services.restic.enable` is false, `rotate-keys.sh` takes `${B2_REPOS?}` instead of
`${B2_REPOS:?}` so empty is legal, and a `b2_due` helper beside `vault_due` and `root_due`
switches off S2, S3 and S7's repository check together. The tool announces
"S2 and S3 skipped" rather than letting numbered steps vanish from the output. Nothing was
deleted: setting `my.services.restic.enable = true` puts
`B2_REPOS="ssd1:… hdd1:…"` back and restores all three steps unchanged, verified by
building the command both ways. So reactivating B2 stays one switch, and the credentials
that still exist — age key, vault, root SSD, headers — roll today.

## The one rule

**No value ever reaches a screen, a transcript, or an editor with a model attached.** The
tool writes each value into `~/rotation-<date>.txt` (mode 600) the instant it exists,
prints only labels, and takes the seven values it needs typed (the current B2 master key
ID and key, the new pair after the console regenerates it, and for the root SSD the current
passphrase and the new one twice) with hidden input. The file is a staging area: it is pasted into the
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
   _Amended 2026-09-04: the rule stays "Bitwarden only", with one recorded exception.
   Bitwarden attachment uploads were broken on 2026-09-03, so both headers and the sbctl
   key tar sit in `nixos-files/drive-boot-keys/` on the HDD and the T7 instead
   (`../boot/2026-09-04_secure-boot-chain.md` has the inventory). The T7 copy is on an
   unencrypted drive until the T7 is locked (the handoff notes, the T7 lock-up step); that
   step is what closes the exception. Closed 2026-09-04 late: the T7 is a Cryptomator
   vault (`../../storage/2026-09-04_t7-lock.md`) and its `drive-boot-keys/` sits inside
   it; the copies on both drives are still the copies, and Bitwarden is still the rule._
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
rotate-keys S2 S3    # roll only the restic password and the B2 keys (S7 verifies and commits regardless)
```

Each run writes its own record, `~/rotation-YYYY-MM-DD_HHMMSS.txt`, named for the moment
it started, and every block inside carries the moment its value was set. The header
backup is written the same way, `~/luks-header-hdd-1_YYYY-MM-DD_HHMMSS.img`, and every
older header in the usual places is destroyed first. Both files exist for one purpose,
the Bitwarden paste and attachment, and are shredded once that is done.

It ends with the things it cannot do: paste the record into Bitwarden, replace the header
attachment there, shred both files, delete the clipboard history database. Then push, and
sign GitHub out again if the machine is parked.

## State

- **2026-09-02, by hand**: all eight rolled once, one step at a time. Produced the
  procedure, the incident list above, and the tool.
- **2026-09-02, `rotate-keys`, three runs**: the first two stopped early (a `config file
  not found` from running outside the repo; a pager opened by the commit hook) and each
  left stale blocks in the day's record file; the third ran S1 to S7 clean at 21:44 and is
  the state now. Every credential on the machine dates from that run. Header backup in
  Bitwarden only; the vault has two slots, passphrase and keyfile; both B2 repositories
  have one key. The fixes those runs produced: the tool changes into the repo, sets
  `GIT_PAGER=cat`, names its record file per run, stamps every value, and keeps the
  header in one place.

## 2026-09-03: the run that half-applied, and what changed because of it

The second full run reached S5 and stopped there, leaving the rotation half applied. It
is the failure the tool was written to prevent, so the cause and the three fixes are
recorded here.

**What happened.** S5 materialised the new keyfile by running `nixos-rebuild switch`
before adding it to a keyslot. The repository's head carried the disk layout staged for
the root reinstall (`subsystems/portability/2026-09-03_root-reinstall.md`), so that
switch built a generation whose root filesystem is a LUKS mapper this machine did not
have. The machine could not boot it, systemd spent three minutes timing out on the
missing device, and the reboot that recovered it killed the run. By then the new keyfile
was written into `secrets.yaml` but was in no keyslot, so the value the reinstalled
machine would deploy opened nothing. The vault itself was never at risk: no slot had
been retired, and the new passphrase from S4 was already added and verified.

**Recovered by hand**, without any switch: the keyfile was decrypted out of `secrets.yaml`
into tmpfs, added to a keyslot authorised by the new passphrase, verified, the old slots
retired, and the header backed up. Final state proved by reading the header back: two
keyslots, one passphrase, one keyfile, both opening the drive.

**Three fixes, all in `rotate-keys.sh`:**

1. **The keyslot is written from tmpfs, not from `/run/secrets`.** Both copies come from
   one variable, so they cannot disagree, and the rotation no longer depends on a switch
   at all. Deployment moved to an optional step after the retirements.
2. **That optional step refuses to switch when the configuration's root filesystem is not
   the one the machine booted from.** It compares the two resolved device paths. This is
   the general form of what went wrong, not a patch for one layout.
3. **The slot-number parser was wrong.** `grep -oE '[0-9]+'` over `0: luks2` returns both
   `0` and the `2` from `luks2`, so every dump line produced a phantom slot which failed
   both key tests and was then handed to `luksKillSlot`. Harmless, because a retirement
   is only ever reached by a slot failing both tests, but it wasted a destructive call on
   a slot number that did not exist. A `sed` capture replaces it. Two failure checks that
   used `&& echo` rather than aborting were also made to abort.

**A fourth change, from the same review.** S7 committed the re-encrypted secrets and
stopped. The copies of this repository on the vault and the T7 kept a `secrets.yaml` only
the retired age key could open, and those are the copies a rebuild-from-backup reaches
for. S7 now pushes and then fast-forwards every checkout named in
`my.security.keyRotation.syncTargets`. A drive that is not mounted is reported and
skipped rather than failing the run, because by that point the credentials are already
rotated. The list is passed newline-separated: a removable drive's mount point can
contain a space.

**A review of those fixes found four more, all in the new code.** Worth recording because
three of them would only have shown up on the machine the reinstall produces:

1. **The root-filesystem guard would have refused forever after the reinstall.** It
   compared `findmnt -no SOURCE /`, and on a btrfs root findmnt prints the subvolume with
   it (`/dev/mapper/cryptroot[/@]`), which resolves to nothing. The comparison could never
   match, so the guard would have silently disabled the deployment step on every future
   run, with a message that reads like a correct refusal. `--nofsroot` fixes it.
2. **The optional step could still abort the run**, which is the whole failure it was
   added to prevent: `set -e` plus an unchecked `systemctl restart` or `mount` would have
   killed the process before the header backup and the commit. It is a function now,
   called with `|| ...`, and every command inside it returns instead of exiting.
3. **`readlink -f` does not fail on a missing final component**, so a configuration
   naming an absent device compared as though it were real. Today's correct refusal was
   accidental. `readlink -e` requires the whole path to exist.
4. **The sync could report success while leaving a checkout behind.** If the push failed,
   the fetch and fast-forward still succeeded against the old commit and printed
   "synced". It now compares the checkout's HEAD against the local one and names both
   when they differ. A detached HEAD skips the whole block rather than fetching
   `origin/HEAD`.

**A fifth defect, found when the next full run was about to start.** Preflight and S4
authorised themselves with `/run/secrets/vault/keyfile`. sops-nix only puts that file
there when the *running* generation was built from the current secrets, which is false
right after a re-key, on a rolled-back generation, and on a freshly installed machine
before its first switch. All three were true on 2026-09-03, so a full run could not even
start. Both now decrypt the keyfile out of `secrets.yaml`, which is the source of truth;
`$KF` is only a deployment of it, and S5b is the step that checks the deployment.

**Still open, and deliberately not fixed here.** `setsec` passes each new value to
`sops --set` on the command line, so every rotated secret is recorded in the audit log in
cleartext as process arguments. On 2026-09-03 that put all seven values in
`/var/log/laurel` on a disk that is about to be wiped, which contains it this time. The
fix is to decrypt to tmpfs, edit the document there, and re-encrypt, so no value is ever
an argument. It is not done under time pressure because it changes the encryption
plumbing and a full run cannot be rehearsed before the reinstall.

## 2026-09-03: the root SSD joins the run

The reinstall put the root on LUKS2 with one passphrase slot and no keyfile (there will
never be one: the passphrase, and later the TPM, are what open it). It joined the tool
the same day, per the runbook's rule that a new encrypted volume joins `rotate-keys` in
the same commit as the change.

**What is different about it.** Every other credential is rolled by a key that still
exists, so the run never needs an old secret. The root has no second key, so its step
asks for the current passphrase (typed hidden) and proves it opens the container before
anything changes; a wrong one stops the run with the disk untouched. The change itself
is `luksChangeKey`, one operation that replaces the slot, followed by a test that the
new value opens the disk and the old one no longer does. The new value is typed, twice,
never generated, and the reason is where the record lives: `~/rotation-*.txt` sits inside
the volume this passphrase unlocks. A generated value the operator has never seen, in a
file behind the prompt that now demands it, is a permanent lockout one power cut away.
Typed, the operator knows it before the disk changes and the record is a copy. It was
also typed at every boot until TPM2 unlock landed on 2026-09-03, and it stays the fallback
at the prompt, so it has to be enterable at a LUKS prompt.

**Where it sits in the order.** S4, after the vault passphrase; S6 takes its header
backup after the vault's, `luks-header-root-ssd_<stamp>.img`, older copies destroyed
first; S7 checks the header holds one slot (two once TPM2 is enrolled) and that the new
passphrase opens the disk. The device comes from the host's initrd LUKS entry through
the module, so a renamed container needs no edit here; an empty value skips every root
step.

**Run it alone.** `rotate-keys root` runs only the root halves of S4 and S6, then S7;
the vault's passphrase and keyfile are untouched. `rotate-keys S4 S6` rolls both drives.
Adding the part also fixed a standing defect in S7: it looked for header files in home
on every run, and after a finished run they are shredded, so a partial run such as
`rotate-keys S2 S3` failed verification and committed nothing. Header checks now run only
when S6 did.

**After TPM2.** Enrolment adds a keyslot, so S6 is re-run afterwards (`rotate-keys S6`),
and the header attachment in Bitwarden replaced. A header from before the enrolment
restores a disk the TPM cannot open.

**Run 2026-09-03.** Every credential rolled that day; the root passphrase at 22:19, with
the TPM keyslot enrolled beside it (Part 6 of the reinstall runbook). `rotate-keys root S6`
re-took the header after each TPM enrolment, at 23:35 and again at 00:56 on 2026-09-04
after the PCR 7 re-bind, so the headers in `drive-boot-keys/` on both drives are current.
Re-taken once more on 2026-09-05 02:02 (`rotate-keys S6 S6`, both containers at once)
after the containers were labelled `ssd-1-luks` and `hdd-1-luks`: a label is header
content, so the old backups would have restored the old names. Older copies shredded.
The reboot that proved it opened the root with no prompt
(`../boot/2026-09-04_secure-boot-chain.md`).
