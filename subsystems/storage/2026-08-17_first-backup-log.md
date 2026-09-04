# 2026-08-17_first-backup-log.md: the day the backups started

_Snapshot: 2026-08-17. Status: **Phase 0 and Phase 1 COMPLETE, and the restore test
passed.** The `ssd1` repository holds 191,374 files and 89.056 GiB, and two files pulled
back out of B2 were sha256-identical to the originals. That sentence is the whole point of
the day: this is a backup, not an upload. Vault M1 and M2 landed the same evening, so the
4 TB disk is encrypted, mounted and self-unlocking, though still empty. Written as a record
of what was done and, more usefully, of the four things that went wrong, three of which the
plan documents would have led the next reader straight into._

## What landed

| | |
|---|---|
| Buckets | `simmeringc-ssd1`, `simmeringc-hdd1`, private, no object lock, no SSE |
| Keys | one per bucket, `listBuckets,listFiles,readFiles,writeFiles`, bucket-scoped |
| Lifecycle | both buckets, `daysFromHidingToDeleting` = 90 |
| Caps | storage $1/day (~4.3 TB), download $1/day (~101 GB), alerts at 75% |
| Transport | B2's S3-compatible API, `s3.us-west-001.backblazeb2.com` |
| Repo | `01521f6b7e`, created 15:55 |
| Commits | 035db09, 76e2a63, 1214768, 66d7abc |

Verified rather than assumed, in each case by asking the system rather than reading a
checkbox:

- **The keys are bucket-scoped.** Authorizing as the `ssd1` key and asking it to list
  buckets returns only its own; asking for `hdd1` is refused outright.
- **The transport is TLS.** Five established connections to the endpoint, all on port 443,
  which also matches restic's default S3 concurrency.
- **The stored objects are opaque.** The bucket holds `config`, `data/`, `index/`, `keys/`,
  `locks/` and nothing else; object names are content hashes. No filename, path, or
  extension reaches Backblaze. restic encrypts the tree structure, not just file contents.
- **The secrets are root-only.** Checked by trying to read them as the user and failing.

## The four things that went wrong

### 1. The wrong product, nearly bought

Backblaze's signup pushes **Computer Backup**, $9/month per machine, which is a different
product from B2 Cloud Storage and **has no Linux client at all**. B2 is metered
pay-as-you-go with no licence and the first 10 GB free. Nothing was bought; the confusion
cost ten minutes and is recorded because the funnel will do this to the next person too.

### 2. The repo password leaked into a transcript

Redacting a decrypt of `secrets.yaml` with a regex keyed on `=`, against a base64 value
that ends in `=`. The mask matched nothing and the password printed in full.

Rotated immediately, and it cost nothing because no repository existed yet. **That window
closed at 15:55.** Rotating the repo password is now `restic key add` / `restic key remove`
against live data rather than a one-line change, and the same is true of the vault's LUKS
passphrase once M1 runs. Both are free exactly once, before there is anything to re-encrypt.

The lesson is narrower than "be careful": **do not filter secrets with a regex.** Print
lengths, print hashes, print nothing. Every later check in this session reported
`len=31 sha=602f1f43` and never a value.

### 3. The native B2 backend refused our keys

The first scheduled run failed outright:

```
Fatal: unable to open repository at b2:simmeringc-ssd1: b2.NewClient:
b2_authorize_account: 400: This request is not currently supported on API version number 3
```

Not a credential fault. Backblaze's **Multi-Bucket Application Keys** can only authorize
against v4 of the native API; `b2 key create --bucket` now mints that shape; restic's b2
backend still calls `b2_authorize_account` at v3. restic/restic#5741, open since March 2026
and unfixed.

The tell had already been visible and was misread as a curiosity: the key reported its
scoping as an `allowed.buckets` **list** rather than the older single `bucketName`. That
list *is* the v4 shape.

Fixed by moving to B2's S3-compatible API, which never makes that call. Chosen over the
alternative — re-minting v3-shaped keys with `b2v3` — because the alternative keeps us on a
backend with a five-month-old open auth bug, and would meet the same class of problem the
next time Backblaze versions something. The S3 backend is also restic's most exercised, and
the move makes the plan's "B2 is interchangeable, not a lock-in" literally true.

Verified before changing anything, by probing the S3 endpoint with the existing key: it
authenticated and reported no repository present, which is the correct answer for an empty
bucket. So the keys never needed re-minting, only the transport changed.

### 4. The account cap stopped the upload at exactly 10.1 GB

Second run: 36 minutes, 10.1 GB, then

```
Fatal: unable to save snapshot: Cannot upload files, storage cap exceeded.
```

B2's Caps & Alerts takes **dollars per day**, and a new account defaults to a cap permitting
only the free 10 GB. The safety net was real and set to the wrong number. Raised to $1/day
for storage and download; this account offers no transaction cap.

Nothing was lost. The 10.1 GB stayed in the repository and the restarted run reused it.

## Two things fixed while in here

**The clipboard was one hour from being uploaded.** `~/.cache/cliphist/db` is 64 MB of the
plaintext of everything copied since 5 July, including the B2 master key pasted during this
very session, and it was world-readable. Excluded (76e2a63) with 57 minutes to spare.

That established a rule the module now states at two sites, because the exclude list had
been deliberately empty and its comment said not to add to it: **the only admissible reason
to exclude a path is that the data must not leave this machine.** Never size, never churn,
never tidiness. Excluding Steam's 36 GB to save $0.25/month was considered and rejected
long ago, correctly; secrecy is a different question with a different answer.

The exclude closes the upload path and does nothing about the local file. That half is
tracked in the app-sandboxing plan.

**Backrest was deleted** (1214768). It was the only reason a B2 credential and the repo
password had to be readable by the user account, and its service and socket were both
inactive, so the exception was being paid for a dashboard that was not running. This ran
S3 of the storage-health plan ahead of its stated ordering; the justification, which does
not generalize, is recorded there.

## The restore test, which is the only line that matters

Ran 20:0x, against snapshot `bbc02c00`, into a scratch directory:

```
Restored 6 / 2 files/dirs (139.765 KiB) in 0:00
IDENTICAL  Screenshot from 2026-07-05 01-11-08.png  (140543 bytes)
IDENTICAL  .bash_history                            (2576 bytes)
```

A binary and a text file, both sha256-identical to the originals. Everything else on this
page was preparation for that.

Two numbers worth keeping beside it. **The first run took 2h51m; the next took 21 seconds**
for the same 89 GiB, because restic only sends changed chunks. And **compression is 1.44x**,
saving 30.6%, which is why the repo is smaller than the source.

Also verified against the snapshot rather than the config: `restic ls latest | grep cliphist`
returns **0 entries**. The clipboard exclusion is real, not just declared.

## What the same evening also landed

**Vault M1 and M2.** The WD 4 TB was wiped, LUKS2-formatted, given a btrfs filesystem
labelled `hdd-1`, and its header backed up before a single byte of data existed. Then made
declarative: a crypttab entry, a sops keyfile in slot 1, and an automount, so it unlocks
without a passphrase and stays asleep until something reads it.

It moved from `/vault` to **`/mnt/hdd-1`** a few hours later, along with the subvolume
(`@vault` → `@hdd1`) and the mapper (`vault` → `hdd1`). Free only because the disk was still
empty. `/mnt` is the conventional home for attached drives, and the rename finished the
naming job: the label, the path and the bucket now all say the same word.

**Absent-disk safety was proven structurally rather than by unplugging**, because it is an
internal SATA disk. `mnt-hdd\x2d1.mount` (`vault.mount` before the move to `/mnt` above)
has an empty `RequiredBy` and `WantedBy`,
`systemd-cryptsetup@hdd1.service` is not pulled in by `cryptsetup.target`, and
`local-fs.target` lists only the automount, under `Wants`. Nothing on the boot path touches
the disk. When it is absent the costs are a ~10s stall then an error on any access, and a
failed monthly scrub. **This changes at M4:** restic fails a job whose path is missing, so
setting `hdd1Path` turns an absent disk into a failed nightly unit, which is correct but new.

## What is still owed

1. **The repo password into Bitwarden.** It currently exists in one place: a sops file whose
   age key sits in plaintext on an unencrypted disk.
2. **The LUKS header backup off this machine.** 16 MiB at
   `~/luks-header-hdd-1_2026-08-17.img`, currently living only on the disk it protects
   against. Useless without the passphrase, so it is safe to store anywhere.
3. **The B2 master key is compromised** and rotation is deferred by decision, to be done as
   a deliberate rehearsal along with the age key. See the endpoint plan.
4. **Prune still runs hourly on this machine**, where the endpoint plan says quarterly and by
   hand. Bounded — a delete-less key can only hide, and the 90-day rule is the window — but
   config and plan disagree and one of them is wrong.
5. **The NVMe is still unencrypted**, which is the largest hole in the whole design and the
   reason all of the above rests on less than it appears to. Phase 3.

_Amended 2026-09-04: 1, 2, 3 and 5 are closed. The repo password and every other value are
in Bitwarden and the B2 master key was rolled with them, by `rotate-keys` on 2026-09-02 and
again 2026-09-03 (`subsystems/security/key-rotation/`). The 2026-08-17 header was destroyed
at that roll; the current vault header sits in `nixos-files/drive-boot-keys/` on the HDD and
the T7 (Bitwarden's uploads were broken; the handoff notes). The root went LUKS2 on 2026-09-03
(`subsystems/portability/2026-09-03_root-reinstall.md`). 4 stands as written, and restic is
off by decision since 2026-09-02, so nothing prunes at all._
