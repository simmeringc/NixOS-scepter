# 2026-08-18_t7-migration-log.md: the night the T7 was emptied

_Snapshot: 2026-08-18. Status: **M3 COMPLETE and verified. M4 NOT STARTED.** All 19
directories of the T7 corpus are placed: 151,841 files and 1.30 TiB on `/mnt/hdd-1`,
114,554 files and 131 GiB on the SSD, every one checked against the source by file count
and byte total. The T7 was never written to and still holds its own copy of everything.
That last sentence is the only reason the night was safe: **nothing on the HDD is backed
up yet**, so the archive currently exists on two disks sitting on the same desk._

## What landed

Copied, never moved, except where marked. Source is the T7 Shield mounted read-only at
`/run/media/simmeringc/T7 Shield/unencrypted`.

### `/mnt/hdd-1` — the finished tier

| | Files | Bytes |
|---|---|---|
| `media_backups` | 7,900 | 600,656,556,546 |
| `production` | 2,265 | 342,507,104,424 |
| `photos_videos` | 12,282 | 195,472,351,534 |
| `business` | 80,981 | 107,340,125,304 |
| `configs_backups` | 2,085 | 77,772,108,523 |
| `camera-roll` | 24,089 | 44,100,564,981 |
| `music` | 3,089 | 26,861,348,487 |
| `AI` | 19,056 | 23,260,221,716 |
| `movies` | 94 | 11,099,271,224 |
| **Total** | **151,841** | **1,429,069,652,739** |

### `/home/simmeringc` — the changing tier

| | Files | Bytes |
|---|---|---|
| `Organized Desktop` | 7,554 | 49,782,230,771 |
| `trading-research` | 776 | 39,480,668,563 |
| `notes/archive` | 36,538 | 32,765,919,905 |
| `dev_cloud` | 40,716 | 7,614,237,521 |
| `Documents` | 2,025 | 6,751,912,277 |
| `writing` | 1,895 | 2,806,200,896 |
| `dev_local` | 13,244 | 1,490,249,837 |
| `notes/testing` | 11,767 | 78,041,818 |
| `apps`, `more_claude_skills`, `notes/Last30Days`, `crypto` | 39 | 3,400,874 |
| **Total** | **114,554** | **140,772,862,462** |

Elapsed: 94 minutes for the first six to the HDD, 19 minutes for the SSD tier, 50 minutes
for the second HDD batch. Both disks were written concurrently only where the destinations
differed; the two HDD batches were serialized deliberately, because two write streams to an
SMR drive interleave into the one workload it is bad at.

## The tier calls, which are not the plan's

The plan's M3 table listed six directories as finished and seven as still changing, and
flagged three as needing a human decision. The decisions made were:

| | Went to | Plan said |
|---|---|---|
| `production` (319 G) | HDD, whole | "splits into finished renders and live edits" |
| `business` (101 G) | HDD | undecided; would have gone to `/home` |
| `AI` (22 G) | HDD | `/home` |
| `apps`, `crypto`, `more_claude_skills` | SSD | absent from the table entirely |

`business` and `AI` were first copied to the SSD with the rest of the changing tier and
then **moved** to the HDD, verified by count and bytes before the SSD side was removed.
That retiering is why `/` fell from 512 G to 388 G.

Consequence worth stating once: the HDD repository is append-only (`prune = [ ]`), so
anything on that disk keeps every version forever rather than ageing out under the SSD's
90-day retention. Correct for finished work, expensive for anything still being edited.

Two names collided with existing home directories and were redirected rather than merged:

- `trading` → `~/trading-research`. `~/trading` is a live code project (flake.nix, `src/`,
  1.1 G); the T7's is 37 G of books, courses and charts. Same name, different things.
- `documents` → `~/Documents`, which was empty, so this was a fill rather than a merge.

## Obsidian: the vault notes were not copied

`notes/Simmeringc Obsidian Vault` stayed on the T7. The SSD already held that vault from
cloud sync, so copying it would have produced a second copy of the same notes.

The **configuration** was overlaid, deliberately and against the 08-16 scan's follow-up #2
("do not import `.obsidian/plugins/`"). The operator's reasoning: the cloud copy is stale
and Obsidian Sync is being retired for Syncthing, so the T7 is the authority. Templater —
the highest-risk item that scan found — was already present in the SSD vault either way, so
the overlay did not introduce it.

The two configs had diverged in **both** directions: 11 plugins only on the T7, 7 only on
the SSD, 46 shared, and config JSONs where each side was newer for different files. The
7 SSD-only plugins were removed on the operator's call that their absence from the T7 was
itself the signal. `community-plugins.json` was then restored from the T7 verbatim, which
disabled four plugins the SSD had enabled (`longform`, `obsidian-spaced-repetition`,
`obsidian-projects`, `update-time-on-edit`).

Result verified two ways: `diff -r` clean, and a SHA-256 over every file's SHA-256 in
sorted path order matching at `d5d825d2b99a5276`, 11,969 files and 83,233,815 bytes on both
sides. The pre-overlay config is at `~/obsidian/2026-08-18_obsidian-config-backup/`, 65 M,
outside the vault so Obsidian will not index it.

That exactness is a moment, not a state: Obsidian rewrites these files on launch and exit.

## Three things the plan documents would have led the next reader wrong on

**`airlock ingest` does not exist.** M3 specifies that finished files "arrive through
`airlock ingest`", and the ingest plan's I1 was never built — `airlock --help` has no such
verb, and only I2 (`security-manager-ingest-sandbox`, `security-manager-ingest-signatures`;
`airlock-ingest-*` until the suite's 2026-08-23 rename) ships. The
migration went ahead on plain `rsync` plus count-and-byte verification, on the grounds that
the security gate I1 exists to provide had already been satisfied for this corpus by the
08-16 scan: 650,273 files scanned, 0 malware. Building a batch tool to re-scan an
already-scanned corpus would have delayed the only step that reduces risk.

**The scan report's exclude advice was stale.** Follow-up #4 counted 336,102 macOS `._*`
files to delete. They had already been deleted: verified 0 `._*` and 0 `.DS_Store` across
the whole corpus, with the file count down from 650,273 to 297,095. The copy therefore ran
with **no excludes at all**, which is also what makes a plain count-and-byte check a valid
verification. An exclude list built from a report rather than from the drive is a way for
something to go missing quietly.

**Setting `hdd1Path` early is wrong, and the host file's comment above `hdd1Path` already
says so.** It was
proposed during this session on the argument that verifying `prune = [ ]` against an empty
repository is free and verifying it after 1.1 TB is not. The counter-argument in the code
comment is better and was already written: the daily timer would snapshot rsync's in-flight
temp files, and because that repository never prunes, the partial blobs would be stored
permanently. The plan's M3-then-M4 order stands.

## What is open

**M4, and it is the whole risk.** `my.services.restic.hdd1Path` is still `null`. 1.30 TiB
exists on the HDD and on the T7, both in this room. Order: raise the B2 daily cap, set
`hdd1Path`, confirm the generated unit carries no `forget`, run the first upload
(~2.5 days at the 5.2 MB/s `ssd1` measured), then restore one file back out. It is not a
backup until that restore succeeds.

**Do not wipe the T7** until M4 has passed its restore test. Until then it is the only
second copy.

**Carried from M1, both minutes of work and both worth doing before a multi-day upload:**
the 17 MB LUKS header at `~/luks-header-hdd-1_2026-08-17.img` has no copy off this machine,
and no Linux live USB exists. The header is the only unrecoverable-when-skipped item in the
vault plan; the USB is the entire mitigation for LUKS+btrfs being Linux-only.

**Carried from the 08-16 scan:** four credentials that looked real are still unrotated.

**One snapshot oddity.** `restic-backups-ssd1` began its run at 03:05, while `business` and
`AI` were still on the SSD, and they were deleted at 04:44 and 04:46 while it was still
walking. Restic tolerates files vanishing mid-run, so that snapshot may carry a partial
copy of both. Harmless: `ssd1` retention ages it out in 90 days.
