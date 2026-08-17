# 2026-08-08_backup-encryption-plan.md: backup, sync, and encryption plan

_Snapshot: 2026-08-08. Status: Phase 1 LANDED 2026-08-08 (sops backbone live; restic
scaffolded-disabled in the host pending the Phase 0 B2 credentials). README §7.4 carries
the amended order. Next action: Phase 0, then flip `my.services.restic.enable` in
`modules/hosts/nixos.nix`._

_**Amended 2026-08-16, twice, and the second amendment is structural.** First: Tier 2
inverted to local-first, on an encrypted disk that did not exist when this was written
(`2026-08-16_media-vault-plan.md`). Second, following from it: **rclone was removed from
the config entirely and restic is now the only backup tool.** rclone earned its place by
mounting the media bucket as a filesystem, which restic cannot do. Once the vault made the
library local, that job disappeared and rclone was left doing nothing restic does not.
Sections below are updated in place; the reasoning is under "Alternatives"._

## Goal

The machine becomes disposable. Everything that matters lives in two things we control:
the git repo (the system) and encrypted cloud storage (the data). A stolen laptop is an
unreadable brick; a dead laptop costs at most one day of changes and an afternoon of
restore. No Dropbox, no third party that can read a byte.

## The two-tier data model

Every file falls on one side of a line, and the line is a folder move we control.

**The line is "does it still change?", not "is it video?"** Anything being edited is Tier 1
and wants a time machine. Anything finished is Tier 2 and wants a mirror. File type does
not enter into it: a finished 40 GB render is Tier 2, and a 200 KB script being worked on
is Tier 1. The old wording drew the line at media-vs-documents, which broke the moment a
large finished thing was not video.

| | Tier 1: working | Tier 2: finished |
|---|---|---|
| What | still changing: notes, docs, code, photos, live projects | finished: media, archives, any file type |
| Primary copy | NVMe (SSD) | the media vault disk (LUKS + btrfs) |
| Cloud role | backup, restic snapshots | backup, restic snapshots |
| Local access | normal files | `~/media`, a symlink into `/vault/media` |
| Version history | 90 days, last week hour by hour | **every snapshot, forever, never pruned** |
| Repository | `b2:simmeringc-ssd1` | `b2:simmeringc-hdd1` |

**The tiers now differ only in retention.** Same tool, same encryption, same verification.
Tier 1 ages snapshots out on a policy because a working file's history stops being
interesting; Tier 2 keeps every snapshot forever because an archive's whole job is that
nothing leaves it. That is the entire distinction, and it is one `pruneOpts` list.

**One repository per physical disk, and the bucket is named after the disk.** `ssd1` backs
up the NVMe, `hdd1` backs up the vault drive. The naming is the whole point: "which bucket
holds my stuff?" is answerable by asking which drive it was on, without opening a config
file. Numbered from 1 so a second disk of either kind is `ssd2`/`hdd2` and nothing needs
renaming to make room.

This replaced a shape that split the NVMe across two repos, an hourly `documents` and a
nightly `home`. That gave two answers to the same question and stored Documents twice. The
redundancy was real but marginal against B2's durability, and it cost more confusion than
it bought safety. One disk, one repo.

Buckets were previously one per *tool*, so a leaked rclone credential could not reach the
restic repo. With one tool that reason is gone, and the reason that replaces it is
stronger. It is retention, and the per-disk split happens to land on the same line:

| | `simmeringc-ssd1` | `simmeringc-hdd1` |
|---|---|---|
| Holds | everything on the NVMe | everything on the vault HDD |
| Prune | yes: 90 days, last week hour by hour | **never** |
| Lifecycle rule | `daysFromHidingToDeleting` ≥ 30, to reap what prune hides | **none, ever** |
| Key capability | delete-less (see the endpoint plan) | delete-less |

Tier 1 *requires* a bucket where deletion can eventually happen, because that is what makes
prune work. The archive requires the opposite. Putting them in one bucket means one
lifecycle rule governing both, and the only way to split it is a prefix-scoped rule, where
a typo in the prefix silently starts deleting the archive. Two buckets makes "nothing is
ever removed from the archive" a property of the storage rather than of a config field.

### Retention on `ssd1`

`--keep-within-hourly 7d` and `--keep-within-daily 90d`: **90 days of history, with the
last week kept hour by hour.** The job runs hourly, which is cheap because restic skips
unchanged files from its local cache, so a run with nothing new is a stat pass rather than
a re-read of 88 GB.

Time-based, never count-based, and that is a security property rather than a preference.
A compromised client can spam snapshots to rotate real history out of a `--keep-last N`
policy; it cannot do that to a window measured in days. Required by the endpoint plan.

The hourly window is what preserves same-day recovery for work in progress, which was the
reason the old `documents` job existed. Folding it into the disk-wide job keeps the
capability and drops the second repo.

This is simpler than what preceded it, and the simplification came from the vault. When
the media tier lived in the cloud, rclone was doing something restic structurally cannot:
presenting a bucket as a browsable filesystem you could stream from. That is a mount, not
a backup. Once the library became a local disk, the only remaining task was "copy files to
B2", which restic already did for everything else.

The split also falls along the hardware: working files live on the SSD, where random IO is
free, and finished files live on the HDD, which is SMR and only good at sequential writes.
The tier rule and the disk that suits it agree, which is why moving a file between tiers
is just a move.

### The two properties holding this up

Neither is enforced by anything but a comment, so both are stated here and at their code:

1. **`~/media` is a symlink, never a bind mount.** The `ssd1` job takes everything under
   `/home` with an empty `exclude` and no `--exclude-caches` (decided 2026-08-16:
   completeness beat a smaller repo, for about $0.25/month). Nothing excludes the library
   by path any more. What keeps 4 TB out of the `ssd1` repo is that restic stores a
   symlink rather than following it. A bind mount there would upload the library into the
   wrong repo, and bill it twice, silently.
2. **The `hdd1` repo is never pruned.** Its `pruneOpts` is empty, which makes the nixpkgs
   module emit no `forget` command at all. Copying `ssd1`'s 90-day policy down for
   consistency, as a tidy-up, would start deleting the only remaining copy of files whose
   local original is long gone, and would not surface for years.

## Tools

All FOSS (BSD/MIT), all in nixpkgs, all declared in this flake. restic speaks to any
S3-compatible backend, so B2 is interchangeable, not a lock-in.

- **restic** (the whole backup layer): client-side AES-256, content-addressed snapshots,
  chunk dedup across versions, cryptographic self-verification. First-class NixOS module
  `services.restic.backups`. One repository per disk, in a bucket named after it: `ssd1`
  hourly with 90-day retention, `hdd1` daily with **no retention at all**. Each gets a
  monthly `check --read-data-subset` timer so the backup proves it restores; `hdd1` uses a
  rotating `1/12` rather than a percentage, so a year of runs covers a multi-terabyte repo
  without one huge night of egress.
- **rclone**: removed 2026-08-16. It is still the right tool for a one-off cloud-to-cloud
  drain (the Phase 2 Dropbox migration below), and `nix shell nixpkgs#rclone` covers that
  without it living in the config.
- **Backblaze B2** (the warehouse): $6/TB/month, free egress up to 3x stored, eleven
  nines durability via 17+3 erasure coding. Two buckets split by retention, not by tool and
  not by drive (see the table above): the Tier 1 bucket carries a 30-day
  keep-hidden-versions lifecycle rule because prune depends on it, the library bucket
  carries no deletion rule at all. Each gets its own delete-less scoped key. Account gets
  spending caps and alerts.
- **sops-nix** (secrets plumbing): B2 keys and repo passwords encrypted inside the git
  repo. Deviation from README §7 step 4: a **standalone age key** (backed up in
  Bitwarden), not one derived from the SSH host key, because the Phase 3 reinstall
  replaces the host key and must not invalidate the secrets that guard the backups.
- **Syncthing** (already running): live device sync for Tier 1. Convenience, not
  safety; it propagates deletions and is never the backup story.
- **Existing pieces**: Immich is enabled with `/srv/immich` empty; when photos land
  there it joins the restic paths. disko + LUKS + lanzaboote + impermanence remain the
  §7 endgame, unchanged except for ordering (below).

## Encryption model

Uniform trust boundary: keys exist only on this machine and in Bitwarden. Backblaze
stores ciphertext in both tiers; a subpoena or breach on their side yields nothing.

- NVMe at rest: LUKS full-disk (Phase 3), TPM auto-unlock, lanzaboote secure boot.
- Media vault at rest: LUKS2, keyfile from sops here and a Bitwarden passphrase for any
  other machine. This is also what keeps the dual-booted Windows out of the library.
- **Both tiers in cloud: restic AES-256 + Poly1305-AES**, key from the repo password via
  scrypt. Encrypts contents, names, paths, and tree structure. One cipher, one password,
  one thing to reason about, where there used to be two.
- A cold offline disk, once one exists: it would hold a `restic copy` of the repos rather
  than a ciphertext mirror. Same tool, second destination, and it inherits the snapshot
  history instead of being a flat copy of one moment.

**Two** absolute passwords, no recovery path for either: the restic repo password and the
age key. Both live in Bitwarden plus one printed sheet somewhere physical. Losing them
loses the data; this is the design, not a flaw. It was three until 2026-08-16, when
dropping rclone dropped its crypt password with it. One fewer irreplaceable secret is a
real reduction in what can go permanently wrong.

## Disks

This is a **desktop**, not a laptop. Earlier drafts said laptop throughout and the theft
model was written around a machine that travels; it does not.

- NVMe (`nvme0n1`): Tier 1 primary. Today **ext4 and unencrypted**: LUKS arrives with the
  Phase 3 reinstall, and until then the age key sits in the clear on this disk.
- 4 TB WD Blue on SATA: the Tier 2 primary, LUKS + btrfs at `/vault`. Details, phases and
  hardware constraints in `2026-08-16_media-vault-plan.md`. It is SMR, which forbids a
  restic *repository* on the disk; the repo lives in B2, so this is satisfied.
- T7 Shield, 1.5 TB used: exFAT, unencrypted, and a portable drive is the thing most
  likely to be lost. Unlike the root disk it needs no reinstall to fix.
- A second large disk, unowned: the offline cold copy. Vacant, because the disk it was
  written for became the primary. No NAS; mobility rules it out.

## What protects what (and the accepted risk)

| Failure | Covered by |
|---|---|
| Drive death, theft, fire | restic to B2, all three repos |
| Fat-fingered delete or overwrite | restic snapshots: months for Tier 1, forever for the library |
| Ransomware or a bad script | restic history; today cannot destroy last Tuesday, in **either** tier |
| Malicious deletion with a stolen B2 key | delete-less scoped key + lifecycle-retained hidden versions |
| B2 account compromise or Backblaze failure | the local originals; `restic copy` to a new backend |
| Backup silently rotting | monthly `restic check --read-data-subset` per repo. **Nothing surfaces the result yet: `2026-08-16_storage-health-plan.md`** |
| A file rotting on local disk | btrfs scrub on the vault; on the NVMe, restic history has the pre-rot version |

**The 2026-08-08 accepted risk is now closed.** This plan used to sign off on: *"Tier 2
damage unnoticed for more than 30 days, after the sync has carried it, is unrecoverable."*
That was the cost of a mirror, which faithfully propagates deletion and corruption. Restic
snapshots do not, and the library repo is never pruned, so there is no window at all: a
file that was ever backed up stays recoverable indefinitely. Closing that hole is the main
reason the consolidation was worth doing, ahead of the tidiness of one tool.

**Accepted residual risk, restated for what is actually left:** the NVMe is unencrypted
today, and it holds the age key that unlocks the B2 credentials. Physical possession of
that disk is currently possession of the backups too. This is the largest remaining hole
in the design and it closes at Phase 3.

## Execution phases

Ordering is the whole trick: backup first, migration second, destructive steps last.
Phases 1-2 are reversible; by Phase 3, restore is a tested operation, not a hope.

**Phase 0 (user, ~10 min):** create the B2 account: two buckets (`simmeringc-ssd1`,
`simmeringc-hdd1`), a delete-less scoped key for each (the capability set the endpoint
plan requires), the 30-day hidden-version lifecycle rule on `simmeringc-ssd1` **and no
deletion rule at all on `simmeringc-hdd1`**, spending caps. Generate the **two** passwords
into Bitwarden. The `hdd1` bucket and key can wait for vault M2 if you would rather do one
thing at a time; nothing needs them until `hdd1Path` is set.

**Phase 1 (secrets, then backup):** sops-nix with the standalone age key; restic feature
module (`features/services/restic.nix`, `my.services.restic.*`) with the `ssd1` job and its
check timer. Rebuild, first backup, then **test-restore a file. A
backup is not done until a restore has succeeded.** This pulls §7 step 4 ahead of step 3;
README §7 gets amended accordingly in the same commit that lands this phase.

**Phase 2 (migrate, kill Dropbox):** drain the Mac (rsync over Tailscale or USB once) and
Dropbox into a deliberate tree; finished bulk goes onto the media vault, not the home dir,
and arrives through `airlock ingest`. Use rclone for the Dropbox pull, from
`nix shell nixpkgs#rclone` rather than the config: cloud-to-cloud is the one thing it is
still clearly best at, and a one-off does not need to be declared. Verify the next
snapshot contains the migrated set, test-restore from it, then cancel Dropbox. Syncthing
carries live sync from here. Ordering: this needs the vault's M1 and M2 done first, and
`hdd1Path` set, or the files land somewhere they have to be moved from later.

**Phase 3 (the encryption endgame, README §7 steps 3+5+6):** disko with LUKS declared
in the layout, one `nixos-anywhere` reinstall (this is the disk wipe the earlier phases
exist to survive); then TPM unlock, then lanzaboote, verifying boot between each;
impermanence last, once real use has taught us what persists.

**Sidecar, any time:** the recommendations do-now batch (earlyoom, nix-ld, fwupd,
fstrim, nh, nom, binary caches, gitleaks hook, CI) and `mcp-nixos`, which rides with
Phase 1 since it reduces option-name hallucination for everything above.

## Cost

Measured 2026-08-16, not estimated. Home is **88 GB** (36 GB of it Steam installs and
4.7 GB downloadable speech models, both kept deliberately), so Tier 1 is ~$0.53/month. The
library at $6/TB: 1 TB is $6/month, 3 TB is $18. Full disaster-restore egress is free at
these ratios. Compare: Dropbox Plus is $120/year for 2 TB, readable by Dropbox.

The 08-08 figure said "~23 GB, ~$0.15/month". That predated measuring, and predated the
decision to stop excluding anything from home.

## Alternatives considered and rejected

- **4TB SSD as the backup**: same room as the machine; theft/fire/spill takes original and
  copy together. Demoted to cold storage, a role still vacant.
- **Hetzner Storage Box**: sound company, weaker product for the primary offsite copy
  (RAID on one box vs erasure-coded cluster; SFTP vs native API; no lifecycle rules).
  Price only wins at multi-TB scale; revisit if the library grows past ~5 TB.
- **rclone for everything** (considered again 2026-08-16, rejected on a measurement).
  Object storage cannot update part of a file, so any change means re-uploading the whole
  object. Thunderbird stores mail as mbox and this machine's `INBOX-1` is a **single
  11.1 GB file** that is rewritten whenever mail arrives. rclone-only would therefore
  upload ~11 GB every day that one email lands, roughly 330 GB/month for one inbox, and
  the nightly run would not finish before the next began. restic's content-defined
  chunking re-uploads only the tail. Beyond bandwidth: a mirror propagates deletion and
  corruption, which is the risk the tier consolidation was done to close.
- **restic-as-archive** (upload the library, delete the local copy): the files would exist
  only in snapshots, watching means mounting one, and one repo becomes a single failure
  domain. An archive is not primary storage. Note this is *not* the same as the current
  design, where the library stays local and restic backs it up.
- **Keeping rclone for the library only** (the design until 2026-08-16). Defensible while
  the tool was also providing a mount. Once it was not, it cost a third absolute password,
  a second bucket and credential, a second mental model, and the accepted-risk window
  above, in exchange for a browsable bucket and slightly lighter operations at multi-TB.
  The counter-argument was restic's index size on a 3 TB repo, roughly three million
  chunks; that concern is real on a NAS or a Pi and not on this machine, which has 30 GB
  of RAM and 16 cores. Measured before deciding, rather than assumed.
- **Dropbox**: server-side keys, sync-not-backup, and the reason this plan exists.
