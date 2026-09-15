# 2026-08-16_media-vault-plan.md: the local media vault

_Snapshot: 2026-08-16. Status: **M1–M4 ALL LANDED. The vault is backed up and proven.**
M1 and M2 2026-08-17, M3 2026-08-18, and M4 — the first upload — finished **2026-08-22
03:59:57** after ~3.5 days, confirmed complete by the next scheduled run adding 0 B against
it as a parent. A full restore test passed the same day (`2026-08-22_restore-test.md`), so
the condition this status block carried from the start is met: it is no longer "two copies
in the same room". The disk is LUKS2 + btrfs, labelled `hdd-1`, mounted at `/mnt/hdd-1`,
unlocking itself from a sops keyfile, and holds **151,841 files and 1.30 TiB**, all verified
against the source. Full account of the migration, including three
places these documents would have misled the next reader, in
`2026-08-18_t7-migration-log.md`. Amends the Tier 2 direction in
`2026-08-08_backup-encryption-plan.md`: the media library becomes local-first on an
encrypted disk, with B2 as its copy rather than its home. Tier 1 is untouched. The stack is
settled: LUKS2 + btrfs, with VeraCrypt over exFAT considered and rejected (see the
alternatives). Backed up by **restic**, not rclone: this document specified `rclone sync` in
its first draft and reversed the same day, once it was clear the vault had removed the only
job rclone did that restic cannot. rclone is gone from the config entirely._

_**Amended 2026-09-04: parked.** The vault no longer unlocks itself:
`my.services.mediaVault.automount = false` since 2026-09-02, so the crypttab entry is
`noauto` only, the udev rule that hid the locked container is off with it, and the disk is
opened by hand (`sudo systemctl restart systemd-cryptsetup@hdd1 && sudo mount /mnt/hdd-1`;
the handoff notes). Restic is off by decision since the same day (`hdd1Path` stays set, so one
host line turns the job back on); the last `hdd1` snapshot is `9ab6704c` of 2026-09-05 02:52, the
final manual one (8.706 MiB on top of `f7eefdca` earlier that night); since
that night the repository keeps 30 days of daily history instead of every snapshot
(`2026-08-08_backup-encryption-plan.md`, the second 2026-09-05 amendment). Since 2026-09-05 the container's LUKS label
is `hdd-1-luks` (the filesystem stays `hdd-1`, the partition label `hdd-1`), so the file
manager shows the padlock and the opened disk under different names; the module opens it
by UUID and is unaffected. The scrub timer and smartd, listed
under "Health" below as missing, are both live. The header copies moved: see the
amendment under "Status 2026-09-02" in the header-backup section._

_**Amended 2026-08-17, four times, and the disk now exists.** (1) M4's external dependency is
gone: the 08-08 Phase 0 landed, so the `simmeringc-hdd1` bucket and its delete-less scoped
key already exist in sops at `restic/b2-env-hdd1`. Nothing outside this document blocks the
vault. (2) The repositories are addressed over B2's **S3-compatible API** rather than
restic's native `b2:` backend, which refuses the current key format — see the 08-08 plan's
Tools. (3) The `hdd1` bucket did **not** end up without a lifecycle rule; both carry 90 days,
which matters at "What backs it up" below. (4) The `media` vs `library` naming question was
answered by neither: the mount is named after the disk, and there is no home symlink at all.
See "Where it mounts". The build itself is written up in `2026-08-17_first-backup-log.md`._

## What it holds

The whole drive is one library of **finished files of any type**, not a video library.
Anything still being edited stays on the NVMe, where restic backs it up hourly and random
IO is free. The tier rule is "does it still change?", not "is it video?" — see the amended
table in `2026-08-08_backup-encryption-plan.md`.

That matters here for one reason: every argument below rests on the files being
write-once, not on them being video. A finished render, a photo archive, a completed
project tree and a film all behave identically for these purposes. The day something on
this disk starts being edited again, it belongs back on the SSD, and that is a move rather
than a redesign.

## Why this exists

The 08-08 plan wrote Tier 2 cloud-first: B2 holds the library, `~/media` is an rclone
window onto it, and a "~4TB external SSD, purchase pending" holds an offline ciphertext
copy. That was the right shape while no large local disk existed.

One does now, and it is installed and empty. That changes the arithmetic enough to invert
the tier:

- A local library plays instantly. No VFS cache, no first-open stall, no dependence on
  the network to watch something.
- The 50 GB LRU cache stops being a necessary workaround and becomes dead weight.
- Egress stops mattering at all.
- The bill does not move, because either arrangement keeps a full copy in the bucket.

## The disk, as found

| | |
|---|---|
| Model | `WDC WD40EZAZ-19SF3B0` |
| Serial (`ID_SERIAL_SHORT`) | `WD-WX22DB02ZKED` |
| Size and bus | 3.6 TiB, SATA, enumerated `/dev/sda` today |
| Recording | **SMR** (shingled), per Western Digital's own model disclosure |
| Layout | GPT: a 16 MB Microsoft Reserved partition plus one NTFS volume labelled `WD Blue` |
| Used | 217 MB of 3.7 TB, all of it NTFS metadata |

The NTFS volume holds `$RECYCLE.BIN` and `System Volume Information` and nothing else.
Those are Windows' automatic per-volume trash and metadata store, created on first touch:
evidence the disk was initialized by Windows and never used, not evidence of data. They
are hidden in Windows and visible here only because Linux does not honor the NTFS hidden
attribute.

### SMR is the one hardware constraint that matters

Shingled recording overlaps tracks, so rewriting in place means reading and re-laying the
neighbours. Long sequential writes are fine. Small random rewrites fall off a cliff.

Two rules follow, and both are load-bearing:

- **This disk must never hold a restic repository.** `restic prune` rewrites pack files,
  which is precisely the SMR worst case; on a full archive it can run for days. Back up
  *from* this disk, never *to* it.
- **No `btrfs balance`, no defragmentation, and expect bulk deletes to be slow.** Nothing
  routine needs either on a single-device archive, so this costs nothing to obey.

Write-once, read-many media is the workload SMR is genuinely good at. The drive suits the
job as long as those two rules hold.

## The problem this solves: Windows reads NTFS

This is a dual-boot machine, and NTFS is the one filesystem the other side reads natively.
Left as found, the media library would sit fully exposed to Search indexing, Defender,
OneDrive, and anything running with a user token over there.

`security/hidden-disks.nix` already blocks the reverse direction, keeping the Windows disk
off this desktop. Nothing blocks Windows from this one. LUKS is the missing reciprocal,
and it is total, because Windows ships no LUKS driver at all.

| | NTFS as found | inside LUKS |
|---|---|---|
| Gets a drive letter in Explorer | yes | no |
| Indexed by Windows Search | yes | no |
| Reachable by Defender, OneDrive, any user-token process | yes | no |
| Encryptable by ransomware running over there | yes | no |
| Destroyable by an accidental "initialize disk" | yes | **yes** |

That last row is the honest limit: LUKS makes the disk unreadable, not indestructible. A
stray initialize wipes the partition table and the header regardless of key strength. The
answers to that row are the offsite copy (M4) and the header backup, not encryption.

## The stack

GPT → one partition → LUKS2 → btrfs → `/mnt/hdd-1`.

Two independent layers rather than one encrypting filesystem, which is the normal Linux
arrangement and is load-bearing here. LUKS operates on blocks and does not know files
exist, so it scrambles directory names, the extent tree and the free-space map without
having to be told they are sensitive. btrfs sits above it and never sees ciphertext. The
practical consequence for this plan: the choice of filesystem and the choice of encryption
are separable, so swapping one later does not disturb the other.

### Why btrfs and not ext4

For a *long-term* archive the failure that actually happens is not a dead disk. It is one
file that silently goes bad and is discovered years later when it is played. btrfs
checksums every data block, so a monthly scrub names the corrupt file; ext4 hands over the
bad bytes without comment.

Single-device btrfs can detect but not repair. Detect, then restore that one file from
B2, is the repair loop, and it is the entire reason to prefer btrfs here. Metadata stays
`dup` (the single-device default) because that is the difference between one bad sector
costing a file and costing a directory tree.

No compression. Video, audio, and images are already compressed, so zstd would burn CPU
to save nothing.

### Why not ZFS

Checksums plus real self-healing, but healing wants a second disk, it is an out-of-tree
module that couples every kernel upgrade to a ZFS release, and it makes the disk awkward
to open on an arbitrary Linux box. Portability is a stated requirement. btrfs is in every
mainline kernel.

## Keys and portability

Two keyslots, each there for a different reason:

- **Slot 0, a passphrase**, stored in Bitwarden beside the other two absolutes. This is
  what makes the disk openable on any **Linux** machine over a cable or a dock. It is never
  typed on this machine in normal use.
- **Slot 1, a keyfile**, delivered by sops-nix under `/run/secrets/`. This is what makes
  the mount silent here.

### Reading this disk without this machine

State the limit exactly, because "portable" oversells it. **LUKS + btrfs is a Linux-only
format in practice.** Neither Windows nor macOS can open it by typing a password:

| | Plug in and unlock? |
|---|---|
| Linux | yes, `cryptsetup open` then mount. Any distro, any live USB |
| Windows | no. WSL2 with the physical disk passed through, cryptsetup inside it |
| macOS | no LUKS and no working btrfs driver. A Linux VM under QEMU, disk passed in |

Both workarounds are real and documented, but they are "run a Linux VM", not "enter
password". Decided 2026-08-16 to accept this, on two grounds:

1. **The cross-platform copy is B2, not the disk.** `rclone` has native macOS and Windows
   builds, so recovery onto foreign hardware is a download with the crypt password, no
   Linux involved. In most scenarios where this machine is gone (fire, theft, travel) the
   disk is gone with it, and B2 is the only copy that matters anyway.

   **Amended 2026-09-15: B2 is gone, and the T7 took over this job.** Both buckets were
   drained and deleted (`2026-08-08_backup-encryption-plan.md`, the 2026-09-15 amendment).
   The cross-platform copy is now the T7's Cryptomator vault, which is a better answer to
   this particular problem than B2 ever was — Cryptomator has native macOS and Windows
   builds and the vault opens with a passphrase and no Linux — and a worse answer to the
   one above it, because a fire or a theft that takes the HDD takes the T7 in the same
   room. Ground 1 held that the disk being local did not matter because the copy that
   mattered was remote. Nothing is remote now, so the ground no longer supports the
   decision; the decision stands anyway, because the T7 makes the Mac-user case work.
2. **A Linux live USB in a drawer** covers the remaining case on any x86 machine. Keep one
   made. This is the whole mitigation, and it costs ten minutes once.

The case this genuinely fails is handing the physical disk to a Mac user. Copy the files
onto something else first; do not redesign the archive around it.

Everything references the LUKS **UUID**, never `/dev/sda`. Kernel names are enumeration
order, and the whole point of this disk is that it moves.

### Back up the LUKS header

`cryptsetup luksHeaderBackup` produces a few megabytes that stand between the operator and
every byte on the disk. Corrupt those sectors, or let one stray write from the other OS
land on them, and 4 TB is gone permanently no matter how good the passphrase was. The
header carries the keyslots, so it is itself sensitive and belongs wherever the age key
lives.

This is the step that gets skipped, and it is the only item on this page that is
unrecoverable when skipped.

**Status 2026-09-02.** Every key on this drive was rolled that day (passphrase, keyfile,
and the age key that guards the keyfile), so the 2026-08-17 header backup became a way to
re-enable dead keys and every copy of it was destroyed. The current backup is the
attachment on the vault passphrase entry in Bitwarden, and nowhere else by decision
(2026-09-02): `rotate-keys` writes each new one to the home directory, stamped, for
attaching, and destroys every older copy it finds. Bitwarden is which is where the age key lives
and where the passphrase will be looked up when the drive is the thing that is broken. The copy in B2 through `ssd1` does not count: it sits behind the
same key chain a recovery would be trying to rebuild. (Since 2026-09-15 there is no copy
in B2 at all; the buckets were deleted.) Still owed for the full recovery
kit: a plain copy on the T7, and a Linux live USB, because `luksHeaderRestore` exists only
on Linux and without it the header and the passphrase together cannot save the drive.

_Amended 2026-09-04: the location changed. Bitwarden's uploads were broken on 2026-09-03, so
the current header (re-taken by that day's roll) sits in `nixos-files/drive-boot-keys/` on
the HDD and on the T7, beside the root SSD's header and the Secure Boot key tar; a recorded
exception until the T7 is locked (the handoff notes, the T7 lock-up step puts the copy inside its
encryption). The T7 copy owed above therefore exists, and the reinstall stick is the Linux
live USB. The host's `my.storage.diskManager.luksHeaderBackup` still names
`~/luks-header-hdd-1_2026-08-17.img`, a file this paragraph says was destroyed and which
the fresh home does not hold, so the Keys page watches nothing; fixed in the host file
separately._

## Mount policy

`fileSystems.<name>.encrypted` is the option that looks correct and is not. It maps
straight onto `boot.initrd.luks.devices` (nixpkgs `nixos/modules/tasks/encrypted-devices.nix`),
so it is an initrd mechanism: it would pull the unlock into stage 1, stall or fail boot
when the disk is absent, and it cannot read a sops secret because sops decrypts long after
initrd. Written down because the option name is a trap for exactly this use case.

The right shape is an `/etc/crypttab` entry marked `noauto`, plus a `fileSystems` entry
carrying `noauto,nofail,x-systemd.automount,noexec,nosuid,nodev,noatime`:

- `x-systemd.automount` with `noauto` mounts on first access, so the path is always
  present and the disk spins up only when something reads it.
- `nofail` keeps an absent disk from blocking or delaying boot. Non-negotiable for
  something meant to be unpluggable.
- `noexec,nosuid,nodev` is the policy `security/udisks-mounts.nix` applies to every other
  data disk. Restated explicitly because a `fileSystems` entry does not pass through
  udisks and would otherwise mount executable.
- `noatime` because every read would otherwise cause a metadata write, which on SMR is a
  real cost for no benefit on an archive.

_Amended 2026-09-04: `x-systemd.automount` and the udev rule that hides the locked container
(M2 below) both hang off `my.services.mediaVault.automount` (`media-vault.nix`). With it off,
as since 2026-09-02, the entry is `noauto` only, nothing mounts on access, and the locked
container is visible to file managers._

The disk stays out of `my.security.hiddenDisks`. Hiding is the control for a volume that
must not reach the desktop; this one is meant to be used from it.

## Where it mounts

**`/mnt/hdd-1`, and no symlink anywhere. Settled 2026-08-17.**

The naming question this section used to pose — `media` or `library` — was answered by
neither. The mount is named after the **disk**, so the filesystem label, the path, and the
B2 bucket all say `hdd-1` and nothing has to be translated in the operator's head. Under
`/mnt` because that is where attached drives conventionally live, and because a name at the
root of the tree reads as "a folder on the SSD" to anyone who has not internalised that `/`
IS the SSD's mount point.

It was `/vault` for about four hours after M1, then moved along with the subvolume
(`@vault` → `@hdd1`) and the device-mapper node (`vault` → `hdd1`). Free only because the
disk was still empty, which is the same argument this plan makes about M1 itself.

**The home symlink is gone from the design, not merely unbuilt.** The paragraphs this
section used to carry were a long warning about it: `~/media` had to be a symlink and never
a bind mount, because restic stores a symlink rather than following it, and the `ssd1` job
takes everything under `/home` with nothing excluded by path. A bind mount there would push
4 TB into the wrong repo silently, on the next hourly run, with no error, and bill it twice.

That was the only guard, and it guarded a convenience. Dropping the shortcut drops the
hazard: the drive is reached at `/mnt/hdd-1` or from the file manager's sidebar, both of
which are outside `/home` and therefore outside the `ssd1` job entirely. Verified against
the snapshot rather than the config on 2026-08-17: `restic ls latest` reports the repository
contains `/home` and `/srv`, and **zero paths beginning `/mnt`**.

Anyone reintroducing a shortcut into the home directory is reintroducing the trap. Do not.

**One name deliberately breaks the pattern.** The device-mapper node is `hdd1`, without the
dash, because systemd escapes dashes in unit instance names: `hdd-1` produces
`systemd-cryptsetup@hdd\x2d1.service`, and that escape then has to survive being written
into fstab and parsed back out. It is invisible plumbing, it is commented at its option, and
it must not be "fixed" to match the others.

A `/mnt/ssd-1.txt` placeholder sits beside the mount so the directory lists one entry per
drive and the SSD's absence reads as an explanation rather than an omission. It describes
the drive tree and nothing else on purpose: anything that changes when the backup config
changes would rot there unnoticed.

## Health

Two timers this disk needs and the config does not have today. Both, plus the surface that
makes their output visible, are planned in `2026-08-16_storage-health-plan.md`; they are
listed here because they are properties of this disk, and there because nothing currently
watches any disk at all.

- **`services.btrfs.autoScrub`**, monthly, scoped to `/mnt/hdd-1`. This is what turns
  checksums into knowledge. A scrub that finds nothing is the report.
- **`services.smartd`**. This is the only spinning disk in the machine and the only one
  with a mechanical failure mode, and nothing currently watches it. It should be running
  self-tests and saying something before the disk dies rather than after.

_Amended 2026-09-04: both live. `services.btrfs.autoScrub` runs monthly from
`media-vault.nix`, and smartd runs under `my.storage.diskManager.smart.enable`, the Disk
Manager's S0._

## What backs it up

**restic, to its own repository named `hdd1`, daily.** Set `my.services.restic.hdd1Path`
to this mount and the job appears; leave it null and it does not exist, because restic
fails a job whose path is absent. _Amended 2026-09-04: `hdd1Path` is set and restic is OFF
by decision (`my.services.restic.enable = false` since 2026-09-02), so the job exists in
shape only until that line flips._

This reversed on 2026-08-16, after the first draft of this document specified `rclone sync`.
The reasoning that changed: rclone earned the media tier by *mounting* the bucket, which
restic cannot do. The vault deleted that job. Once the library is a local disk, the only
task left is copying files to B2, and the plan was still carrying a second tool, a second
bucket, a second credential and a third absolute password to do what restic already did for
everything else. The full argument is in the 08-08 plan's alternatives.

**The `hdd1` repo is never pruned.** Empty `pruneOpts`, which makes the nixpkgs module emit
no `forget` command at all (verified against the generated unit, not just the option). That
is what makes it an archive: a file that was ever backed up stays recoverable, even if the
local original is deleted and years pass. It is also the single most dangerous line in the
module to tidy up, so it is commented at the site.

**Amended 2026-08-17: that line now carries more weight than it was designed to.** The
08-08 plan paired it with a second, independent guard — no lifecycle deletion rule at all on
the `simmeringc-hdd1` bucket — so that a broken config still could not remove anything. Both
buckets were instead normalized to the same 90-day `daysFromHidingToDeleting`, by decision.

So the archive now rests on exactly two things: this empty list, and the `hdd1` key having
no delete capability. Nothing sits behind them. Add "sensible retention" here and restic
will hide archive packs, and Backblaze will delete them for real a month later. Under the
original design that mistake was survivable. It is not any more.

Verification uses `--read-data-subset=50G` monthly rather than a percentage, so no one night
pulls hundreds of gigabytes. The `1/12` first specified here was implemented as a fixed
twelfth that re-read the same packs every month; restore-test finding 3 replaced it.

To be exact about the SMR rule, because it is easy to over-read: it forbids a restic
*repository living on this disk*, where prune's random rewrites would crawl. It says nothing
about restic reading *from* this disk to a remote repo, which is sequential and fine. The
repo lives in B2, so the rule is satisfied.

**What this closed.** The `rclone sync` design accepted a real risk: a mirror propagates
damage, so corrupting or deleting a file here would push that to B2 within a day, leaving
only B2's hidden-version window to catch it. Snapshots remove the window entirely.
That, not tool-count tidiness, is why the change was worth making.

### The encryption chain, end to end

Three independent layers, and no plaintext ever leaves the machine:

| Where | By what | Key held by |
|---|---|---|
| At rest on the disk | LUKS2 | sops keyfile here, passphrase in Bitwarden |
| In transit to B2 | TLS | n/a |
| At rest in B2 | restic AES-256 + Poly1305 | the repo password, Bitwarden only |

restic encrypts **client-side**, before upload, and covers file contents, names, paths and
tree structure. Backblaze stores ciphertext it cannot read.

What it does not conceal: the approximate total size and the shape of the upload over time.
Names, contents and directory structure are all hidden, which is slightly stronger than the
`rclone crypt` arrangement this replaced, since restic hides the tree as well.

Two consequences worth stating once. The repo is browsable through `restic mount`, not by
looking at the bucket; the B2 console shows opaque pack files. (Backrest was the other
answer here until it was deleted on 2026-08-17; see the storage-health plan's S3.) And the
repo password has no recovery path, so losing it makes the offsite copy permanently
unreadable. That is the design working, not a flaw, but it makes the password exactly as
valuable as the library. It is shared with the `ssd1` repo, so there is one such
password rather than two.

Files arriving from outside go through `airlock ingest` before they land here. That door
(I1 of the ingest plan) was never built; see the corrections under M3 below.

## What protects what (and the accepted risk)

| Failure | Covered by |
|---|---|
| Windows reading, indexing, or encrypting the library | LUKS; no driver exists on that side |
| Disk death, theft, fire | the `hdd1` restic repo in B2 (M4) |
| Silent bitrot | btrfs checksums + monthly scrub, then per-file restore from the repo |
| Mechanical failure with warning | smartd self-tests |
| Fat-fingered delete, noticed at any time | restic snapshots, kept forever, never pruned |
| Windows wiping the partition table | the B2 repo. LUKS does not help here |
| LUKS header corruption | the header backup, and nothing else |

**Accepted residual risk, on the record:** between M1 and M4 the library is a single copy on
a single SMR disk with nothing offsite. That window must stay short, and nothing
irreplaceable should leave the Mac or Dropbox until M4 has completed *and* been
restore-tested.

The hidden-version-window risk this document originally carried is **gone**, not accepted. It was a
property of mirroring, and there is no mirror any more: a file that was ever snapshotted
stays recoverable indefinitely, because the `hdd1` repo is never pruned.

## Cost

Unchanged. B2 bills what is stored, not what the disk holds, so the library size is the
number that matters and 4 TB of capacity is not: 1 TB is $6/month, 3 TB is $18.

## Execution phases

Nothing writes to the disk before M1, and M1 is the destructive step. It is free today
because the disk is empty and expensive once it holds 3 TB, which is the whole argument
for doing it before the migration rather than after.

**M0 (confirm):** verify nothing on the disk is wanted. Already true as of this snapshot:
217 MB of NTFS metadata and two empty Windows folders.

**M1 (format, destructive, operator present) — LANDED 2026-08-17.** GPT wiped, one
partition, `luksFormat` (LUKS2, argon2id), passphrase into Bitwarden, `mkfs.btrfs -m dup`,
subvolume created. `luksHeaderBackup` ran immediately, before any data existed: 16 MiB at
`~/luks-header-hdd-1_2026-08-17.img`, mode 600. The script refused to continue if that file
were missing or under 1 MB, because it is the one step here that is unrecoverable when
skipped.

Every device reference was by serial (`/dev/disk/by-id/ata-...WD-WX22DB02ZKED`), never
`/dev/sdX`, with an assertion on the serial, the size, and an explicit refusal if the path
resolved to the T7 or to an NVMe. Kernel letters are enumeration order and `/dev/sdb` held
the only copy of 1.5 TB.

**Two items from this phase are still open:** the header backup has no copy off this
machine, and no Linux live USB has been made. That USB is the entire mitigation for the
Linux-only limit above, and the moment to make one is before it is needed. _Amended
2026-09-04: both closed. The header copies sit in `nixos-files/drive-boot-keys/` on the HDD
and the T7 (the amendment under "Status 2026-09-02" above), and the reinstall stick
(`nixos-graphical-26.05`) is the live USB._

**M2 (declare) — LANDED 2026-08-17** (`7a95046`, moved to `/mnt` in `69a0125`).
`modules/features/services/media-vault.nix` exposing `my.services.mediaVault.*`: the sops
keyfile secret in LUKS slot 1, the crypttab entry, the `fileSystems` entry, the scrub timer,
and a udev rule hiding the locked container from file managers so the sidebar shows one
entry rather than two identically-labelled ones. _Amended 2026-09-04: the automount flag
and the udev rule are both gated on `mediaVault.automount`, off since 2026-09-02._

`smartd` did **not** ship with it. It watches every disk in the machine rather than this
one, so it belongs to the storage-health plan's S0, and it is still not enabled. _Amended
2026-09-04: enabled with S0 (`my.storage.diskManager.smart.enable`), live._

**The disk-present half of the reboot verification landed 2026-08-18:** a clean boot
(5.06s userspace, zero failed units), the automount armed at login, and the first access
two minutes later triggered `systemd-cryptsetup@hdd1` to unlock from the sops keyfile and
mount, exactly the deferred-until-touched behaviour the design wanted. The disk-absent
half remains a structural argument, because the operator cannot unplug an internal SATA
disk without opening the case:
`mnt-hdd\x2d1.mount` has an empty `RequiredBy` and `WantedBy`, `systemd-cryptsetup@hdd1.service` is
not pulled in by `cryptsetup.target`, and `local-fs.target` lists only the automount, under
`Wants` rather than `Requires`. Nothing on the boot path touches the disk, so an absent one
cannot hang or fail boot.

**M3 (fill) — LANDED 2026-08-18.** 151,841 files and 1.30 TiB on the disk, 114,554 files
and 131 GiB to `/home`, every directory verified by file count and byte total against the
T7, which was mounted read-only throughout and still holds its own copy. Numbers, the tier
calls actually made, and the Obsidian handling are in `2026-08-18_t7-migration-log.md`.

Three corrections to what follows, since the section below is now history rather than plan.
**It did not arrive through `airlock ingest`:** that command does not exist, I1 was never
built, and the corpus had already been scanned clean on 08-16, so plain `rsync` plus a
count-and-byte check was the right trade rather than building a tool to re-scan it.
**The excludes below were unnecessary:** the macOS junk had already been deleted (0 `._*`
and 0 `.DS_Store`, file count down from 650,273 to 297,095), so the copy ran with no
filters at all, which is what makes a count comparison a valid verification. **The three
"human call" directories went to the disk, not split:** `production` whole, plus `business`
and `AI`, which this table had assigned to `/home`.

The original text follows. The 08-08 Phase 2 migration, redirected: finished files land on
the vault instead of being uploaded to a bucket, and arrive through `airlock ingest`.

The source is the T7 Shield, measured 2026-08-17: **1.54 TB across 19 directories**, already
sorted by subject. The tier rule ("does it still change?") sorts most of them on sight:

| → `/mnt/hdd-1` (finished) | | → `/home` (still changing) | |
|---|---|---|---|
| `media-backups` | 560 G | `notes` | 48 G |
| `photos-videos` | 183 G | `trading` | 37 G |
| `configs-backups` | 73 G | `AI` | 24 G |
| `camera-roll` | 43 G | `dev-cloud` | 13 G |
| `music` | 25 G | `documents` | 6.5 G |
| `movies` | 10 G | `dev-local` | 3.2 G |
| | | `writing` | 2.9 G |

`media-backups` is not backups. It is a topical library of courses, podcasts and books, and
it is the single largest thing on the disk.

**Three need a human call and are the reason this phase is not mechanical:** `production`
(319 G, splits into finished renders and live edits), `business` (109 G, finished client work
versus current), and `Organized Desktop` (47 G across 31 subdirectories, which reads as a
triage pile rather than a tier).

Watch the SSD side while deciding. Home is 88 GB today and the root disk has 632 GB free; if
`business` and half of `Organized Desktop` land in home, that is ~480 GB used on a 931 GB
disk that also holds the nix store and 36 GB of Steam.

**Copy, do not move.** The T7 stays intact until M4 has succeeded, because until then it is
the only second copy of that 1.54 TB.

**M4 (copy it offsite) — STARTED 2026-08-18.** The B2 daily cap was raised to $10 first,
`hdd1Path` was set to `/mnt/hdd-1` (`7b2117a`), and the one option did prove to be the
entire wiring: the switch started `restic-backups-hdd1.timer` and `restic-verify-hdd1.timer`
and decrypted the `restic/b2-env-hdd1` secret. The unit was started by hand at 20:25; the
pre-start created repository `c038984a76` in the bucket and the first upload is running at
a measured ~5 MB/s, on pace for roughly three days. Interruptions are cheap: the daily
03:30 timer no-ops while this run holds the lock, and a restarted run skips chunks the
repo already has. What remains of this phase: **restore-test one file out of the repo**
when the upload lands. Same rule as Tier 1: it is not a backup until a
restore has succeeded.

The original phase text follows.
Set
`my.services.restic.hdd1Path` to the mount, which is the entire wiring — the job, its
timer and its verify timer all follow from that one option. Run the first upload, then
restore-test one file out of the repo.

Check one thing explicitly at M4, because it is the failure that would not announce itself:
confirm `systemctl cat restic-backups-hdd1.service` contains **no `forget`**. An empty
`pruneOpts` is what guarantees that, and this is the moment to see it with your own eyes
rather than trust the option. That check got more important on 2026-08-17, not less: with
both buckets on the same 90-day lifecycle rule, this is one of only two things keeping the
archive append-only, rather than one of three.

**Checked 2026-08-18, before the first run: clean.** No `forget` or `prune` anywhere in
the built unit, its pre-start, or its post-stop — and the ssd1 unit's own
`restic forget --prune` line was read alongside as the positive control proving the check
would have seen one.

Budget the first upload properly. `ssd1` moved 88 GB at a steady 5.2 MB/s, so roughly
1.1 TB of library is on the order of **two and a half days** of continuous upload. Raise the
B2 daily storage cap before starting rather than discovering it partway; the cap is in
dollars per day and it stops uploads dead when hit.

M4 is the phase where the library stops being one disk away from gone. Until it lands, the
accepted risk above is the actual posture rather than a hypothetical.

## Alternatives considered and rejected

- **Leave it NTFS.** Keeps the disk readable from Windows, which is the entire problem.
  Also gives up checksums and permissions, and NTFS gains nothing here because the disk is
  deliberately not shared with the other OS.
- **ext4 inside LUKS.** Simpler, one less thing to know, and fine for everything except
  the failure this disk will actually see. Silent bitrot on a decade-old archive is the
  case being designed for, and ext4 cannot detect it.
- **VeraCrypt over exFAT.** The only arrangement that is both encrypted and openable by
  typing a password on Windows and macOS, which is a real advantage and the reason this
  was seriously considered on 2026-08-16 rather than dismissed. Rejected because keeping
  that property forces exFAT inside, and exFAT gives up the three things this disk is being
  built for: no checksums (so bitrot stays silent, which is the whole point of the
  filesystem choice above), no journaling (a yanked cable can corrupt the filesystem), and
  no real permissions. Secondary: VeraCrypt is an independent project rather than kernel
  code, which is a worse bet for something intended to stay readable for a decade, and it
  integrates poorly with crypttab and sops. Encryption speed is *not* a factor either way;
  the platters are the bottleneck on an SMR disk. The trade was rare inconvenience against
  rare silent data loss, and the inconvenience won.
- **Use this disk as the offline ciphertext copy** (what 08-08 specified). Still coherent,
  and strictly the safer arrangement, because the copy then lives on a disk that is
  normally unplugged. Rejected because a ciphertext mirror is not browsable: it is a safety
  copy, not storage anyone uses, and usable local storage was the requirement. That
  offline-copy role is not gone, it is vacant, and a second disk can fill it later.
- **Hide the disk from udisks**, the way `hidden-disks.nix` hides the Windows disk. Wrong
  control: hiding keeps a volume away from this desktop, and this volume is meant to be
  used from it. It also does nothing about the threat that matters, which lives on the
  other side of the dual boot.
- **Windows-side ACLs on the NTFS volume.** Asking the OS being excluded to exclude itself.
