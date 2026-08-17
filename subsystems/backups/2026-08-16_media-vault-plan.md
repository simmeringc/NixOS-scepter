# 2026-08-16_media-vault-plan.md: the local media vault

_Snapshot: 2026-08-16. Status: PLANNED. No code, and nothing written to the disk. Amends
the Tier 2 direction in `2026-08-08_backup-encryption-plan.md`: the media library becomes
local-first on an encrypted disk, with B2 as its copy rather than its home. Tier 1 is
untouched. The stack is settled: LUKS2 + btrfs, with VeraCrypt over exFAT considered and
rejected (see the alternatives). The one open item is the `media` vs `library` naming, due
at M2. Next action: M1, which is destructive and wants the operator present._

## What it holds

The whole drive is one library of **finished files of any type**, not a video library.
Anything still being edited stays on the NVMe, where restic backs it up nightly and random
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

GPT → one partition → LUKS2 → btrfs → `/vault`.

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

- **Slot 0, a passphrase**, stored in Bitwarden beside the other three absolutes. This is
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

The disk stays out of `my.security.hiddenDisks`. Hiding is the control for a volume that
must not reach the desktop; this one is meant to be used from it.

## Where it mounts

`/vault`, with the library under it and a symlink from the home directory pointing at it.

**A symlink, never a bind mount.** restic stores a symlink rather than following it, so
the library stays out of the Tier 1 repo. This was belt-and-braces when `restic.nix` also
excluded `~/media` by path. It is not any more: on 2026-08-16 the home job's exclude list
was emptied by decision, so every path under `/home` is backed up with nothing skipped.
The symlink is now the **only** thing standing between this design and 4 TB of library
being uploaded into the restic repo and billed a second time.

Convert it to a bind mount and that happens silently, on the next nightly run, with no
error. Anyone touching this: the guard is the symlink. `restic.nix` carries the same
warning at both the exclude list and the header.

**Open decision, settle at M2: `media` or `library`.** `~/media` is the name the 08-08
plan reserved, that `restic.nix` excludes by literal path, and that `rclone-media.nix`
bookmarks in Thunar. It is also now wrong, because the drive holds any finished file type
rather than video. Renaming to `~/library` costs three edits (the restic exclude, the
Thunar bookmark, the module filename) and is free today, because both modules are
scaffolded-disabled and neither has ever run. It stops being free the moment the first
backup uploads under the old name. Recommendation: rename at M2, before M4 uploads
anything.

## Health

Two timers this disk needs and the config does not have today:

- **`services.btrfs.autoScrub`**, monthly, scoped to `/vault`. This is what turns
  checksums into knowledge. A scrub that finds nothing is the report.
- **`services.smartd`**. This is the only spinning disk in the machine and the only one
  with a mechanical failure mode, and nothing currently watches it. It should be running
  self-tests and saying something before the disk dies rather than after.

## What backs it up

`rclone sync` through the existing `crypt` remote into the B2 media bucket, which is the
tool `rclone-media.nix` is already built around. What changes is direction: that module
mounts the bucket today, and would instead push to it.

Not restic, for the reason the 08-08 plan already records under "restic for everything":
dedup buys nothing on already-compressed files, snapshots of a write-once library are
noise, and **prune is designed to delete old snapshots**, which on an archive means the
backup expires on a schedule. Delete a file locally, fail to notice for a year, and prune
eventually ages out the last snapshot holding it. A local primary does not change that
argument.

To be exact about the scope of the SMR rule, because it is easy to over-read: it forbids a
restic *repository living on this disk*, where prune's random rewrites would crawl. It says
nothing about restic reading *from* this disk to a remote repo, which is sequential and
fine. The reasons against that are the ones above, not the hardware.

The trade-off this accepts, plainly: **a mirror propagates damage.** Corrupt or delete a
file here and the next sync pushes that to B2, where restic would have kept last month's
copy. Three things cover it, and all three must actually be in place: the 30-day
keep-hidden-versions lifecycle rule on the bucket, the btrfs scrub that catches corruption
*before* a sync carries it, and the rule that anything irreplaceable belongs in Tier 1
instead.

### The encryption chain, end to end

Three independent layers, three different keys, and no plaintext ever leaves the machine:

| Where | By what | Key held by |
|---|---|---|
| At rest on the disk | LUKS2 | sops keyfile here, passphrase in Bitwarden |
| In transit to B2 | TLS | n/a |
| At rest in B2 | rclone crypt (NaCl secretbox) | the crypt password, Bitwarden only |

`rclone crypt` encrypts **client-side**, before upload, and covers filenames and directory
names as well as contents. Backblaze stores ciphertext it cannot read, which is the same
guarantee restic gives Tier 1 with a different cipher.

What it does not conceal: approximate file sizes, file counts, and the shape of the
directory tree. Names and contents are hidden, structure is not. Irrelevant for a library,
worth knowing rather than assuming.

Consequence worth stating once: the bucket is browsable only through `rclone` with the
config. The B2 web console shows encrypted names. And the crypt password has no recovery
path, so losing it makes the offsite copy permanently unreadable. That is the design
working, not a flaw, but it makes the password exactly as valuable as the library.

Media arriving from outside goes through `airlock ingest` before it lands here. That door
is already built.

## What protects what (and the accepted risk)

| Failure | Covered by |
|---|---|
| Windows reading, indexing, or encrypting the library | LUKS; no driver exists on that side |
| Disk death, theft, fire | the B2 media bucket (M4) |
| Silent bitrot | btrfs checksums + monthly scrub, then per-file restore from B2 |
| Mechanical failure with warning | smartd self-tests |
| Fat-fingered delete | B2 30-day keep-hidden-versions lifecycle rule |
| Windows wiping the partition table | the B2 copy. LUKS does not help here |
| LUKS header corruption | the header backup, and nothing else |

**Accepted residual risk, on the record:** between M1 and M4 the library is a single copy
on a single SMR disk with nothing offsite. That window must stay short, and nothing
irreplaceable should leave the Mac or Dropbox until M4 has completed *and* been
restore-tested. Tier 2 damage unnoticed past the 30-day lifecycle window remains
unrecoverable, unchanged from 08-08.

## Cost

Unchanged. B2 bills what is stored, not what the disk holds, so the library size is the
number that matters and 4 TB of capacity is not: 1 TB is $6/month, 3 TB is $18.

## Execution phases

Nothing writes to the disk before M1, and M1 is the destructive step. It is free today
because the disk is empty and expensive once it holds 3 TB, which is the whole argument
for doing it before the migration rather than after.

**M0 (confirm):** verify nothing on the disk is wanted. Already true as of this snapshot:
217 MB of NTFS metadata and two empty Windows folders.

**M1 (format, destructive, operator present):** wipe the GPT, one partition, `luksFormat`
(LUKS2, argon2id), passphrase into Bitwarden, `mkfs.btrfs`, create the subvolume. Then
immediately `luksHeaderBackup`, stored beside the age key. Nothing proceeds until that
backup exists. Also write a Linux live USB and put it in a drawer: it is the entire
mitigation for the Linux-only limit above, and the moment to make one is before it is
needed rather than after.

**M2 (declare):** `modules/features/services/media-vault.nix` exposing
`my.services.mediaVault.*`: the sops keyfile secret, the crypttab entry, the `fileSystems`
entry, and the scrub timer, with `smartd` alongside. Host toggle in
`modules/hosts/nixos.nix`. Verify by rebooting twice, once with the disk attached and once
with it detached; the detached boot is what catches a missing `nofail`.

**M3 (fill):** the 08-08 Phase 2 migration, redirected. Bulk video lands on `/vault/media`
instead of being uploaded to the bucket, and arrives through `airlock ingest`.

**M4 (copy it offsite):** needs the 08-08 Phase 0 B2 credentials. Rewire `rclone-media.nix`
from mount to sync, run the first full upload, then **restore-test one file out of the
bucket**. Same rule as Tier 1: it is not a backup until a restore has succeeded.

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
