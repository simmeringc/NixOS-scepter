# 2026-08-08_backup-encryption-plan.md: backup, sync, and encryption plan

_Snapshot: 2026-08-08. Status: Phase 1 LANDED 2026-08-08 (sops backbone live; restic +
rclone modules scaffolded-disabled in the host pending the Phase 0 B2 credentials).
README §7.4 carries the amended order. Next action: Phase 0, then flip the two
`my.services.*` toggles in `modules/hosts/nixos.nix`._

_**Amended 2026-08-16:** Tier 2 inverts to local-first, on an encrypted disk that did not
exist when this was written. Everything about Tier 1 stands. The Tier 2 rows below are
updated in place and the reasoning lives in `2026-08-16_media-vault-plan.md`._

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
| Primary copy | NVMe (SSD) | the media vault disk (local, LUKS + btrfs) |
| Cloud role | backup (restic snapshots) | backup (rclone crypt sync) |
| Local access | normal files | `~/media`, a symlink into `/vault/media` |
| Version history | months of snapshots, pruned by policy | 30-day B2 undelete (lifecycle rule) |
| Second copy | the B2 restic repo | the B2 media bucket |

Both tiers are now local-first with a cloud backup, differing in tool rather than in
direction: restic for Tier 1 because a file being edited needs a time machine, rclone
crypt for Tier 2 because a mirror is enough for a file that will never change again.

restic never touches Tier 2, but as of 2026-08-16 that is **no longer enforced by an
exclude list**. The home job takes everything under `/home` with an empty `exclude` and no
`--exclude-caches`, by decision: completeness beat a smaller repo, and the difference is
about $0.25/month. The only thing keeping the 4 TB library out of the restic repo is that
`~/media` is a symlink, which restic stores rather than follows. That single property is
now load-bearing.

The split also falls along the hardware: working files live on the SSD, where random IO
is free, and finished files live on the HDD, which is SMR and only good at sequential
writes. The tier rule and the disk that suits it happen to agree, which is why moving a
file between tiers is just a move.

The Tier 2 direction was originally the opposite (B2 primary, `~/media` an rclone window
onto it, streaming on demand). It changed on 2026-08-16 when a 4 TB disk arrived in the
machine: see `2026-08-16_media-vault-plan.md` for the disk, the SMR constraint it carries,
and why the exclusion above must stay a symlink rather than become a bind mount.

## Tools

All FOSS (BSD/MIT), all in nixpkgs, all declared in this flake. Both storage tools
speak to any S3-compatible backend, so B2 is interchangeable, not a lock-in.

- **restic** (Tier 1 archivist): client-side AES-256, content-addressed snapshots,
  chunk dedup across versions, cryptographic self-verification. First-class NixOS
  module `services.restic.backups`. Two jobs: hourly notes/documents with deep
  retention, nightly full-home with normal retention, plus a monthly
  `check --read-data-subset` timer so the backup proves it restores.
- **rclone** (Tier 2 courier): mounts the media bucket at `~/media` via a small
  systemd unit (no ready-made NixOS mount module; ~15 lines of our own). The **crypt**
  backend wraps the bucket in client-side XSalsa20-Poly1305 with encrypted filenames;
  block-level encryption means seek/stream still works through the mount. VFS cache
  keeps a bounded LRU of recently-used files locally.
- **Backblaze B2** (the warehouse): $6/TB/month, free egress up to 3x stored, eleven
  nines durability via 17+3 erasure coding. Two buckets, one per tier, each with its
  own scoped application key so no single credential reaches both. Media bucket gets a
  30-day keep-hidden-versions lifecycle rule; account gets spending caps/alerts.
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
- Tier 1 in cloud: restic AES-256 + Poly1305-AES, key from repo password via scrypt.
  Encrypts contents, names, paths, tree structure.
- Tier 2 in cloud, and on a cold disk once one exists: rclone crypt (NaCl secretbox),
  contents and filenames. The cold disk would sync the **raw ciphertext bucket**, so the
  drawer drive is as unreadable as the cloud.

Three absolute passwords, no recovery path for any of them: restic repo, rclone crypt,
age key. All three live in Bitwarden plus one printed sheet somewhere physical. Losing
them loses the data; this is the design, not a flaw.

## Disks

- Laptop NVMe: Tier 1 primary. LUKS-encrypted in Phase 3.
- 4 TB WD Blue on SATA: the Tier 2 primary, LUKS + btrfs at `/vault`. Details, phases
  and hardware constraints in `2026-08-16_media-vault-plan.md`. It is SMR, so it must
  never hold a restic repository.
- A second large disk, unowned: the offline cold copy of the media bucket, `rclone sync`
  of the ciphertext, refreshed when plugged in and stored unplugged. This role was
  written for the disk above and is now vacant, because that disk became the primary.
  No NAS; mobility rules it out.

## What protects what (and the accepted risk)

| Failure | Covered by |
|---|---|
| Drive death, laptop loss, theft | LUKS (secrecy) + restic/B2 (Tier 1) + bucket (Tier 2) |
| Fat-fingered delete or overwrite | restic snapshots (months) / B2 undelete (30 days) |
| Ransomware, bad sync | restic append-only history; today cannot destroy last Tuesday |
| Malicious deletion with a stolen B2 key | per-bucket scoped keys + lifecycle-retained hidden versions |
| B2 account compromise or Backblaze failure | the local vault disk (Tier 2); restic `copy` to a new backend (Tier 1) |
| Backup silently rotting | monthly `restic check --read-data-subset` timer |

**Accepted residual risk, on the record:** Tier 2 damage unnoticed for more than 30
days, after the SSD has synced the damage, is unrecoverable. Bulk media is
write-once/read-rarely, so the exposure is small. Footage that is irreplaceable-precious
gets moved onto the laptop into restic territory; the tier line is a folder move.
Upgrade path if the worry proves real: rotate two SSDs or slow the sync cadence.

## Execution phases

Ordering is the whole trick: backup first, migration second, destructive steps last.
Phases 1-2 are reversible; by Phase 3, restore is a tested operation, not a hope.

**Phase 0 (user, ~10 min):** create the B2 account: two buckets, two scoped keys,
lifecycle rule on media, spending caps. Generate the three passwords into Bitwarden.

**Phase 1 (secrets, then backup):** sops-nix with the standalone age key; restic
feature module (`features/services/restic.nix`, `my.services.restic.*`) with both jobs
and the check timer; rclone crypt mount unit sharing the sops plumbing. Rebuild, first
backup, then **test-restore a file. A backup is not done until a restore has
succeeded.** This pulls §7 step 4 ahead of step 3; README §7 gets amended accordingly
in the same commit that lands this phase.

**Phase 2 (migrate, kill Dropbox):** drain the Mac (rsync over Tailscale or USB once)
and Dropbox (rclone) into a deliberate tree; bulk video goes onto the media vault, not
the home dir, and arrives through `airlock ingest`. Verify the next snapshot contains the
migrated set, test-restore from it, then cancel Dropbox. Syncthing carries live sync from
here. Ordering: this needs the vault's M1 and M2 done first, or the video lands somewhere
it has to be moved from later.

**Phase 3 (the encryption endgame, README §7 steps 3+5+6):** disko with LUKS declared
in the layout, one `nixos-anywhere` reinstall (this is the disk wipe the earlier phases
exist to survive); then TPM unlock, then lanzaboote, verifying boot between each;
impermanence last, once real use has taught us what persists.

**Sidecar, any time:** the recommendations do-now batch (earlyoom, nix-ld, fwupd,
fstrim, nh, nom, binary caches, gitleaks hook, CI) and `mcp-nixos`, which rides with
Phase 1 since it reduces option-name hallucination for everything above.

## Cost

Tier 1 at today's ~23 GB: ~$0.15/month. Media tier at $6/TB: a 1 TB library is
$6/month, 4 TB is $24/month. Full disaster-restore egress is free at these ratios.
Compare: Dropbox Plus is $120/year for 2 TB, readable by Dropbox.

## Alternatives considered and rejected

- **4TB SSD as the backup**: lives in the same bag as the laptop; theft/fire/spill
  takes original and copy together. Demoted to Tier 2 cold storage.
- **Hetzner Storage Box**: sound company, weaker product for the primary offsite copy
  (RAID on one box vs erasure-coded cluster; SFTP vs native API; no lifecycle rules).
  Price only wins at multi-TB scale; revisit if the media tier grows past ~5 TB.
- **rclone for everything**: an encrypted mirror faithfully mirrors damage; no
  snapshots, no append-only history, no verification. Tier 1 needs the time machine.
- **restic for everything / restic-as-archive** (upload videos, delete local): the
  videos would exist only in old snapshots, which the prune policy is designed to
  delete; watching means digging through snapshot mounts; one repo becomes a single
  failure domain. An archive is not primary storage.
- **Dropbox**: server-side keys, sync-not-backup, and the reason this plan exists.
