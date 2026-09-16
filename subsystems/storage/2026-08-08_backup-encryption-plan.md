# 2026-08-08_backup-encryption-plan.md: backup, sync, and encryption plan

_Snapshot: 2026-08-08. Status: **EXECUTED, then retired by decision.** Both tiers were real,
restore-tested backups: Phases 0 and 1 landed 2026-08-17 with a restore test the same day
(`2026-08-17_first-backup-log.md`), the vault's first upload finished 2026-08-22, and both
repositories were then proven restorable end to end, 211 checks and 0 failures including
the vault's first deep verify (`2026-08-22_restore-test.md`)._

_**Amended 2026-09-15: the cloud tier is retired.** With the machine out of daily use, both
B2 buckets were emptied and deleted, each re-listed at zero before removal, and both scoped
application keys revoked; a fresh authorization then reported zero buckets and zero keys.
Two local encrypted copies remain, verified identical by checksum. Read the plan below as
the record of a system that was designed, built and proven, not as a description of one
that is running._

_**What the drain left pointing at nothing.** `modules/features/services/restic.nix` and
its two jobs, the `restic/b2-env-ssd1` and `restic/b2-env-hdd1` entries in
`secrets/secrets.yaml`, the restic repository password beside them, and step S3 of
`rotate-keys`, which rolls bucket keys against buckets that no longer exist. None of it
runs (`my.services.restic.enable = false` since 2026-09-02), so none of it is urgent, and
none of it was removed in the same pass as the deletion. Turning restic back on is no
longer one host line: it needs a repository somewhere first._

_**Amended 2026-09-04: Phase 3 landed.** The reinstall put the root on LUKS2
(`2026-09-03_root-reinstall.md`), TPM2 unlock and lanzaboote followed the same night,
verified by reboot; the record is `subsystems/security/boot/2026-09-04_secure-boot-chain.md`. The
residual risk this plan carried, the age key in the clear on an unencrypted root, is
closed. Impermanence is separated out of this plan into
`backlog/2026-09-04_impermanence.md` and decided against for a traditional desktop; it was
a hygiene property filed here by adjacency, not a storage goal. Restic itself is OFF by
decision since 2026-09-02 (`my.services.restic.enable = false`; the box is parked, not in
daily use): no timers exist, `/run/secrets/restic` is not installed, and the last snapshots
are `ssd1` `f339e2d3` and `hdd1` `9ab6704c` of 2026-09-05 02:52, taken by hand after the final
state gathering with the host line flipped on for one switch, the first pair under the
30-day policy (parents `d6b30336` and `f7eefdca` of the same night; the 2026-09-04 pair
`ce7da9fc` and `ef7beb8f` before those). The hourly and daily cadences below describe the shape one host line
turns back on. What this plan still lists as undone: Phase 2, the Dropbox drain, deferred by
decision (the handoff notes)._

_**Amended 2026-09-03: Phase 3 started.** disko and the LUKS2 root layout are committed and
the reinstall is staged from the T7: `subsystems/portability/2026-09-03_root-reinstall.md`.
TPM unlock and lanzaboote remain after it._

_**Amended 2026-08-18: Phase 3 is sequenced, not started.** Decided today: the NVMe LUKS
reinstall waits for the vault M4 restore test, for two reasons; the reinstall should not
interrupt a multi-day upload running from this machine, and the disk wipe it performs is
exactly what the backups exist to survive, so both repos must be proven restorable first
(`ssd1` is; `hdd1` is not yet). The residual risk below (the age key in the clear on an
unencrypted NVMe) stands until then. The one preparable piece is authoring the disko
layout in the repo ahead of reinstall day._

_**Amended 2026-08-17, on four counts, all of them things the plan got wrong rather than
things that changed.** The repositories are reached over B2's **S3-compatible API**, not
restic's native `b2:` backend; both buckets carry the **same** lifecycle rule rather than
the split described below; the exclude list is **no longer empty**; and Backrest has been
**deleted**. Each is argued at its section. The day is written up end to end in
`2026-08-17_first-backup-log.md`, including two failures this document would otherwise
have led the next reader into._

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
| Local access | normal files | `/mnt/hdd-1` directly. **No home symlink** |
| Version history | 90 days, last week hour by hour | **every snapshot, forever, never pruned** (both 30 days since 2026-09-05, see the amendment of that date) |
| Repository | `s3:<endpoint>/simmeringc-ssd1` | `s3:<endpoint>/simmeringc-hdd1` |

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
| Prune | yes: 90 days, last week hour by hour (30 since 2026-09-05) | **never** (30 days daily since 2026-09-05) |
| Lifecycle rule | `daysFromHidingToDeleting` = 90, to reap what prune hides (30 since 2026-09-05) | 90, same **(see below)** (30) |
| Key capability | delete-less (see the endpoint plan) | delete-less |

Tier 1 *requires* a bucket where deletion can eventually happen, because that is what makes
prune work. The archive requires the opposite. Putting them in one bucket means one
lifecycle rule governing both, and the only way to split it is a prefix-scoped rule, where
a typo in the prefix silently starts deleting the archive. Two buckets keeps that a
property of the storage, and it also means a leaked credential reaches one repository
rather than both.

**Amended 2026-08-17: the lifecycle rules were normalized, and the archive lost a lock.**
This document specified no deletion rule at all on `simmeringc-hdd1`, so that "nothing is
ever removed from the archive" would hold even if the config were broken. Both buckets were
instead set to the same 90-day rule, on the operator's decision to normalize across drives
rather than reason about two.

State the cost plainly, because the table above no longer carries it. The archive is now
held open by exactly two things, `pruneOpts = [ ]` in `restic.nix` and the `hdd1` key having
no delete capability, and there is nothing behind them. If someone adds "sensible retention"
to that empty list as a tidy-up, restic will hide archive packs, and Backblaze will really
delete them ninety days later. Under the original design it would not have.

**Amended 2026-09-05: the two clocks, read from the API.** Both buckets carry one
lifecycle rule, `daysFromHidingToDeleting` = 30 (not the 90 above; the console shows it as
"keep prior versions for 30 days"), `daysFromUploadingToHiding` unset, no object lock.
That clock starts only when a file is deleted or replaced; a file that merely sits there is
never touched by it. The other clock is restic's own policy, `--keep-within-hourly 7d` and
`--keep-within-daily 90d` on `ssd1`, none on `hdd1`, and it runs only inside a backup job.
With restic off (since 2026-09-02) no job runs, nothing is hidden, and both final snapshots
(`ssd1` `f339e2d3`, `hdd1` `9ab6704c`) stay for as long as the buckets exist. If restic is
ever switched on again more than 30 days later, the first run would prune today's
snapshots: tag them (`restic tag --add final f339e2d3`, and `9ab6704c` in the other
repository) and add `--keep-tag final` to both prune lists first. `hdd1` needs nothing; it is never pruned.

**Amended 2026-09-05, later the same night: one number everywhere, 30 days on both
repositories.** The operator's decision, for congruence with the buckets' 30-day rule and
so that a deletion is known to be final after 30 days on restic's side as well as
Backblaze's: `ssd1` keeps `--keep-within-hourly 7d --keep-within-daily 30d`, `hdd1` keeps
`--keep-within-daily 30d`. This ends the append-only archive argued for above and in the
vault plan; the cost is stated in `restic.nix` at the `hdd1` prune list: a file removed
from the vault and not missed within 30 days is gone from the backup. The tag advice in
the previous paragraph now applies to both repositories. The policy runs only inside a
job, so with restic off nothing changes until it is switched on again.

Both remaining guards are real and are commented at their sites. This is a thinner defence
than designed, not an absent one, and it was a deliberate trade of depth for one rule
instead of two.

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

1. **No path into `/mnt` from `/home`: no symlink, and never a bind mount.** The `ssd1`
   job takes everything under `/home` with no `--exclude-caches` (decided 2026-08-16:
   completeness beat a smaller repo, for about $0.25/month). Nothing excludes the library
   by path. What keeps 4 TB out of the `ssd1` repo is that the vault is reached at
   `/mnt/hdd-1` directly and nothing under `/home` points at it. A symlink would be stored
   as a symlink rather than followed, so it would be safe; a bind mount would upload the
   library into the wrong repo, and bill it twice, silently. _Amended 2026-09-04: this
   replaces "`~/media` is a symlink". There never was a home symlink; M2 answered the
   naming question with none (the table above, `media-vault.nix`)._
2. **The `hdd1` repo is never pruned.** Its `pruneOpts` is empty, which makes the nixpkgs
   module emit no `forget` command at all. Copying `ssd1`'s 90-day policy down for
   consistency, as a tidy-up, would start deleting the only remaining copy of files whose
   local original is long gone, and would not surface for years. Since the lifecycle rules
   were normalized on 2026-08-17 this is one of only two things holding the archive open,
   rather than one of three.

### A third property, added 2026-08-17

**The `ssd1` exclude list is not empty, and what may go in it is bounded.** This document
said "empty `exclude`" throughout, and the module's own comment said not to add to it.
Both were arguing about *size*: excluding Steam's 36 GB to save $0.25/month was considered
and rejected, correctly.

Secrecy is a different question with a different answer. `~/.cache/cliphist` is now
excluded, because cliphist stores the plaintext of everything ever copied and is therefore
an accidental credential store. A snapshot kept 90 days would outlive the rotation of
anything pasted once. Caught before the first run, so no snapshot ever contained it.

The rule this establishes, stated once so the list cannot grow by drift: **the only
admissible reason to exclude a path is that the data must not leave this machine.** Never
size, never churn, never tidiness. Each entry says what it is and why, because an excluded
path is a deliberate hole in the restore.

## Tools

All FOSS (BSD/MIT), all in nixpkgs, all declared in this flake. restic speaks to any
S3-compatible backend, so B2 is interchangeable, not a lock-in. As of 2026-08-17 that is
literal rather than aspirational: the repositories are addressed through B2's
S3-compatible endpoint, so moving providers is a change of one option.

- **restic** (the whole backup layer): client-side AES-256, content-addressed snapshots,
  chunk dedup across versions, cryptographic self-verification. First-class NixOS module
  `services.restic.backups`. One repository per disk, in a bucket named after it: `ssd1`
  hourly with 90-day retention, `hdd1` daily with **no retention at all**. Each gets a
  monthly `check --read-data-subset` timer so the backup proves it restores; `hdd1` reads a
  fixed `50G` per run rather than a percentage (`verifySubset` in `services/restic.nix`), so
  a multi-terabyte repo never costs one huge night of egress. The `1/12` first written here
  re-read the same fixed twelfth every month; restore-test finding 3.
- **rclone**: removed 2026-08-16. It is still the right tool for a one-off cloud-to-cloud
  drain (the Phase 2 Dropbox migration below), and `nix shell nixpkgs#rclone` covers that
  without it living in the config.
- **Backblaze B2** (the warehouse): **$6.95/TB/month** (measured on the pricing page
  2026-08-17; this document said $6, which was the pre-2023 price), free egress up to 3x
  stored, eleven nines durability via 17+3 erasure coding. Two buckets, one per disk, each
  with its own delete-less scoped key; both carry the same 90-day keep-hidden-versions rule
  since the normalization above. Account gets spending caps and alerts.

  **Reached over the S3-compatible API, not restic's native `b2:` backend, and that is
  forced rather than preferred.** Backblaze's Multi-Bucket Application Keys (which is what
  `b2 key create --bucket` now mints) can only authorize against v4 of the native API, and
  restic's b2 backend still calls `b2_authorize_account` at v3. The pairing fails outright
  (`400: This request is not currently supported on API version number 3`); restic/restic#5741,
  open since March 2026. The S3 path never makes that call, so the version question cannot
  recur, and it is restic's most exercised backend besides. The endpoint is **region-specific**
  (`s3.us-west-001.backblazeb2.com`), so a bucket created elsewhere needs its own.

  **Buy nothing.** B2 Cloud Storage is metered pay-as-you-go with no licence and the first
  10 GB free. Backblaze's other product, Computer Backup, is $9/month per machine and has
  no Linux client at all; the signup flow pushes it, and it is not this.
- **sops-nix** (secrets plumbing): B2 keys and repo passwords encrypted inside the git
  repo. Deviation from `backlog/2026-08-19_staged-rollout.md` step 4: a **standalone age key** (backed up in
  Bitwarden), not one derived from the SSH host key, because the Phase 3 reinstall
  replaces the host key and must not invalidate the secrets that guard the backups.
- **Syncthing** (already running): live device sync for Tier 1. Convenience, not
  safety; it propagates deletions and is never the backup story.
- **Existing pieces**: Immich is enabled with `/srv/immich` empty; when photos land
  there it joins the restic paths. disko + LUKS + lanzaboote + impermanence remain the
  endgame in `backlog/2026-08-19_staged-rollout.md`, unchanged except for ordering (below).
  _Amended 2026-09-04: the first three landed 2026-09-03; impermanence was separated out
  and declined (`backlog/2026-09-04_impermanence.md`)._

## Encryption model

Uniform trust boundary: keys exist only on this machine and in Bitwarden. Backblaze
stores ciphertext in both tiers; a subpoena or breach on their side yields nothing.

- NVMe at rest: LUKS2 since the 2026-09-03 reinstall
  (`subsystems/portability/2026-09-03_root-reinstall.md`): two keyslots, a passphrase
  (the fallback, in Bitwarden) and a TPM2 slot bound to PCR 7 that opens the disk at boot
  with no prompt, under a boot chain signed with this machine's own keys (lanzaboote;
  `subsystems/security/boot/2026-09-04_secure-boot-chain.md`). `rotate-keys root` rolls
  the passphrase and `rotate-keys root S6` re-takes the header after every keyslot change
  (`subsystems/security/key-rotation/`). The root and vault headers, and the Secure Boot
  signing keys as a tar, sit in `nixos-files/drive-boot-keys/` on the HDD and the T7:
  Bitwarden is the rule, its uploads were broken on 2026-09-03, and the drive copies are
  a recorded exception until the T7 is locked (the handoff notes).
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

- NVMe (`nvme0n1`): Tier 1 primary. **LUKS2 + btrfs since 2026-09-03**, declared in
  `hardware/nixos-scepter.nix`; ext4 and unencrypted before that, with the age key in the clear.
- 4 TB WD Blue on SATA: the Tier 2 primary, LUKS + btrfs at `/mnt/hdd-1`. Details, phases and
  hardware constraints in `2026-08-16_media-vault-plan.md`. It is SMR, which forbids a
  restic *repository* on the disk; the repo lives in B2, so this is satisfied.
- T7 Shield, 1.5 TB used: exFAT, unencrypted, and a portable drive is the thing most
  likely to be lost. Unlike the root disk it needs no reinstall to fix.
- A second large disk, unowned: the offline cold copy. Vacant, because the disk it was
  written for became the primary. No NAS; mobility rules it out.

## What protects what (and the accepted risk)

| Failure | Covered by |
|---|---|
| Drive death, theft, fire | restic to B2, both repos |
| Fat-fingered delete or overwrite | restic snapshots: months for Tier 1, forever for the library |
| Ransomware or a bad script | restic history; today cannot destroy last Tuesday, in **either** tier |
| Malicious deletion with a stolen B2 key | delete-less scoped key + lifecycle-retained hidden versions |
| B2 account compromise or Backblaze failure | the local originals; `restic copy` to a new backend |
| Backup silently rotting | monthly `restic check` per repo, results surfaced by Disk Manager since 2026-08-17 |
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
in the design and it closes at Phase 3. _Amended 2026-09-04: closed. The root has been
LUKS2 since the 2026-09-03 reinstall, opened by the TPM under Secure Boot; the paragraph
above is the state this plan was written against._

## Execution phases

Ordering is the whole trick: backup first, migration second, destructive steps last.
Phases 1-2 are reversible; by Phase 3, restore is a tested operation, not a hope.

**Phase 0: LANDED 2026-08-17 (commit 035db09).** Two buckets (`simmeringc-ssd1`,
`simmeringc-hdd1`), private, no object lock, a delete-less scoped key for each. Both ended
up on the same 90-day lifecycle rule rather than the split specified here; see the bucket
table. Caps set in dollars per day. Full account of the day, including the two things that
went wrong, in `2026-08-17_first-backup-log.md`.

Two traps worth carrying forward, both of which cost time:

- **Do not mint the keys in the web console.** Its "Read and Write" preset includes
  `deleteFiles`, which voids the whole delete-less premise. The exact capability set needs
  the CLI, and that needs the master key, which therefore has to be handled once. In nixpkgs
  the binary is `b2v4`, not `b2`.
- **B2's Object Lock must stay off.** It looks like exactly the immutability this design
  wants, and restic cannot operate inside it: normal operation rewrites the index and pack
  files, and the lock blocks that (restic/restic#2202). The delete-less key plus the 90-day
  window is the ransomware answer instead.

**Phase 1: LANDED 2026-08-17 (035db09, 76e2a63, 66d7abc).** sops-nix with the standalone
age key; restic feature module with the `ssd1` job and its check timer; repository created
15:55. **The test-restore passed later that day**, files came back out of B2
sha256-identical (`2026-08-17_first-backup-log.md`), which is what turned the upload into
a backup. This pulls step 4 ahead of step 3 in `backlog/2026-08-19_staged-rollout.md`, which is
amended accordingly.

**Phase 2 (migrate, kill Dropbox):** drain the Mac (rsync over Tailscale or USB once) and
Dropbox into a deliberate tree; finished bulk goes onto the media vault, not the home dir,
and arrives through `airlock ingest`. Use rclone for the Dropbox pull, from
`nix shell nixpkgs#rclone` rather than the config: cloud-to-cloud is the one thing it is
still clearly best at, and a one-off does not need to be declared. Verify the next
snapshot contains the migrated set, test-restore from it, then cancel Dropbox. Syncthing
carries live sync from here. Ordering: this needs the vault's M1 and M2 done first, and
`hdd1Path` set, or the files land somewhere they have to be moved from later.

**Phase 3 (the encryption endgame, `backlog/2026-08-19_staged-rollout.md` steps 3+5+6):** disko with LUKS declared
in the layout, one `nixos-anywhere` reinstall (this is the disk wipe the earlier phases
exist to survive); then TPM unlock, then lanzaboote, verifying boot between each;
impermanence last, once real use has taught us what persists. _Amended 2026-09-04:
landed 2026-09-03 in that order, the reinstall by day and TPM2 unlock and lanzaboote the
same night (`subsystems/portability/2026-09-03_root-reinstall.md`, Parts 6 and 7);
impermanence declined (`backlog/2026-09-04_impermanence.md`)._

**Sidecar, any time:** the recommendations do-now batch (earlyoom, nix-ld, fwupd,
fstrim, nh, nom, binary caches, gitleaks hook, CI) and `mcp-nixos`, which rides with
Phase 1 since it reduces option-name hallucination for everything above.

## Cost

Measured, not estimated, and repriced 2026-08-17 at B2's actual **$6.95/TB/month**. Home is
**88 GB** (36 GB of it Steam installs and 4.7 GB downloadable speech models, both kept
deliberately). The T7's 1.5 TB was measured the same day and splits roughly 1.1 TB finished
to the vault, the rest into home.

| | Size | Monthly |
|---|---|---|
| `ssd1` today | 88 GB | $0.61 |
| `ssd1` after the T7 migration | ~480 GB | $3.34 |
| `hdd1` library | ~1.1 TB | $7.65 |
| **Total, fully migrated** | ~1.6 TB | **~$11** |

Full disaster-restore egress is free at these ratios. Compare: Dropbox Plus is $120/year
for 2 TB, readable by Dropbox.

Two earlier figures in this document were wrong and are superseded. "~23 GB, ~$0.15/month"
predated measuring home at all. "$6/TB" was Backblaze's pre-2023 price, carried forward
without checking.

**Set the account caps to match, and know that they bite.** B2's Caps & Alerts page takes
**dollars per day**, and a new account defaults to a cap that permits only the free 10 GB.
The first real upload ran 36 minutes, pushed exactly 10.1 GB, and died on it. Storage and
download caps are set to $1/day each (~4.3 TB stored, ~101 GB egress), with alerts to phone
and email at 75%. This account offers only those two caps; there is no transaction cap to
set.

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
