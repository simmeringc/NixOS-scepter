# 2026-08-22_restore-test.md: proving both repositories restore

_Snapshot: 2026-08-22. Status: **the gate is CLOSED. 211 checks passed, 0 failed, across
both B2 repositories, and the vault's deep verify ran for the first time.** The rule this
subsystem has held since the first backup — a repository is not a backup until something has
been restored out of it — is now satisfied for `hdd1` as well as `ssd1`, so Phase 3 is
unblocked. The harness is `disk-manager restore-test` and its artifacts live with it. The
day also found four bugs, three of them in code written to prevent exactly the kind of
silent failure they were causing._

## What was proven

The vault's first upload finished at 03:59:57 this morning — 151,841 files and 1.300 TiB,
confirmed complete rather than merely finished by the next scheduled run adding 0 B against
it as a parent. This test is what turned that into a backup.

| | hdd1 (vault) | ssd1 |
|---|---|---|
| Snapshot | `a1cd9a48` | `7fd41383` |
| Files | 151,841 | 342,076 |
| Structure (`restic check`) | clean | clean |
| Sampled, restored, sha256 vs live | 45 files | 158 files |
| Subtree restored and `diff -r`'d | 316 files | 395 files |
| Read through `restic mount` | identical | identical |
| Deep verify (`--read-data-subset=50G`) | clean, 579s | clean, 566s |

Samples are drawn **from the snapshot**, never from the filesystem. A file missing from the
backup therefore cannot quietly exclude itself from its own test, which is the failure a
test written the obvious way around would have.

The four skips are all `ssd1` and all correct: `.zsh_history`, `.claude.json`,
`AlternateServices.bin` and `Inbox.msf` changed on disk between the snapshot and the
comparison. A file edited after a backup is not a backup failure.

## The four bugs

Each one had been reporting health it had not observed, which is the specific failure this
subsystem exists to make impossible.

**1. The vault disk was missing from the health app entirely.** No row, no reason — three
disks listed on a four-disk machine. The standby guard read
`$s.power_mode? // "" | ascii_downcase`, and `//` substitutes only for null and false, so a
`power_mode` that is present but not a string went straight into `ascii_downcase` and threw.
smartctl emits no `power_mode` for NVMe, so the three NVMe drives never reached the line and
the one SATA drive — the 4 TB archive — was the only disk that could hit it. A guard that
fires on exactly one device is a guard with no test coverage.

It was found by fixing the *reporting* rather than by reading the code again: the collector
had been swallowing the parse failure and restoring its accumulator minus the device, so the
first change was to make a failed row say why. The next tick printed the jq error.

**2. Unit results were green when they should not have been, in two different ways.**
`systemd`'s `Result` property is cleared back to `success` by `systemctl reset-failed`,
which `nixos-rebuild switch` runs — so a verify that died at 04:00 read as passing five
hours later. `Result` is also `success` on a unit that has **never run**, that being its
initial value. Both lies were live: `restic-verify-hdd1` had exited 11 and
`restic-verify-ssd1` had never once executed. Reading `ExecMainStatus` and
`ExecMainStartTimestamp` alongside it separates never-run, failed and succeeded.

**3. The monthly deep verify was reading the same twelfth forever, and could not afford
even that.** `--read-data-subset=1/12` was chosen with a comment claiming it rotated.
restic's man page is explicit that `n/t` selects a *specific* part and that only a
percentage or a size gives a random subset, and the source is plainer still —
`selectPacksByBucket` partitions on the first byte of the pack id, while the size and
percentage paths reseed from `time.Now().UnixNano()` on every run. So it would have verified
8.3% of the archive and never the rest. It was also unaffordable: a twelfth of 1.3 TiB is
~108 GiB against a B2 download cap of roughly 101 GB/day. Now `50G`, which is random per
run, accumulates coverage, and costs a known amount.

**4. `disk-manager restore` could not restore 960 of the files it is responsible for.**
`restic restore --include` takes a **glob** and the command was handing it a literal path,
so every `[`, `]`, `*` and `?` in a real filename was pattern syntax: `[Gmail].sbd` is a
character class matching one of G,m,a,i,l, and matches nothing. 800 files on the vault and
160 on the SSD are in that class — Audible product ids, `[All Episodes]` folders, every
Thunderbird `[Gmail].sbd`.

The dangerous half is that it did not look like a failure. restic exits 0 when a pattern
matches nothing, printing `Summary: Restored 0 files/dirs (0 B)`, so the command went on to
say "Restored into …" over an empty directory. Fixed by escaping the metacharacters and by
asserting the file arrived instead of trusting the exit code.

**How it was found, and the lesson that outlives it.** Three sampled files came back
missing, and all three happened to be bracketed. That was luck. Had the sampler drawn none,
a clean pass would have been recorded over a restore path that could not restore 960 files.
So name shape is now a sampling axis in its own right, with a guaranteed quota, beside
directory and size: **a class the test does not deliberately cover is a class it cannot make
any claim about.**

## The stale lock

The vault's deep verify had never run, and not for want of a timer. A lock created
2026-08-21 17:41 by the initial upload was still in the bucket with its process a day dead.
`restic check` needs an *exclusive* lock, so it waited the full hour `--retry-lock` allows
and gave up; with no retry and no second timer that month, the verify simply did not happen.

Backups were unaffected throughout, because they take a **shared** lock — which is exactly
why this went unnoticed. The failure mode is specifically "verification silently never
happens", and only this test would have caught it. The harness now clears stale locks before
a deep verify, after checking no restic is running, escalating to `--remove-all` if a normal
`unlock` will not shift them.

## What this changes

- **Phase 3 is unblocked** — the disko reinstall and root LUKS, which is what closes the
  standing hole of the age key sitting in plaintext on an unencrypted root disk.
  `backlog/2026-08-19_staged-rollout.md` carries the order.
- **S2 of the storage-health plan is met.** `disk-manager browse` is backed by
  `restic mount`, and a file has now been read back through it on both repositories.
- **The T7 can be wiped** whenever wanted. It has held the archive's second copy since the
  migration precisely because the vault was unproven; it no longer is. _Amended 2026-09-04:
  superseded. The T7 is again the second copy of everything (the HDD was mirrored from it on
  2026-09-02), restic is off by decision so B2 is frozen at the 2026-09-02 snapshots, and the
  the handoff notes list locks the T7 rather than wiping it._

## The scrub, run the same night

The vault had never been scrubbed. It has now, and it is clean:

```
Duration:         2:26:38
Total to scrub:   1.30 TiB
Rate:             155.27 MiB/s
Error summary:    no errors found
```

Every allocated block re-read and checked against its crc32c: zero corrected, zero
uncorrectable, zero unverified. Alongside the drive's SMART record (`PASSED`, reallocated,
pending and offline-uncorrectable all zero) and a long self-test that completed without
error at 9,259 hours, that is three independent checks agreeing the disk is healthy.

Worth knowing what a scrub can and cannot do here. Data on this filesystem is `single` and
metadata is `dup`, so a metadata error would be repaired from the second copy while a **data**
error can only be detected and named. That naming is the point: a scrub says which file
rotted, and the restore path proven above is how it comes back. Neither half is much use
alone.

Its result now has somewhere durable to live — `/var/lib/disk-manager/scrub-history.jsonl`,
via `disk-manager scrubs`. Before that it existed only in btrfs's last-run status file and in
a journal that holds about a day on this machine, so a monthly check was becoming
unanswerable within a day of each run. _Amended 2026-09-04: durable across reboots, not
across the 2026-09-03 root reinstall, which left `/var/lib/disk-manager` empty; this scrub's
record is gone from the machine and the numbers above are what remains of it._

## The apparatus, and where it lives

**`disk-manager restore-test`.** Not a script in this directory. The first version of this
was a one-off run by hand and then a pair of files under `tools/` here, and both were the
wrong shape: a rule that has to be remembered is a rule that stops being applied, and a test
log is neither system configuration nor a design record, which is all this repo holds.

```
disk-manager restore-test [--deep 50G] [--repo hdd1] [--budget N] [--keep N]
disk-manager restore-tests          every run this machine has done, with its verdict
```

Artifacts go to `/var/lib/disk-manager/restore-test/<stamp>/`, pruned to the last `--keep`
runs, with a `result.json` the collector reads so the application can say when the last test
ran and whether it passed. Restored data goes to scratch and is deleted; the snapshot
inventory, which is tens of megabytes and regenerable, never lands in a retained directory
at all. _Amended 2026-09-04: this run's artifacts no longer exist on this machine; the root
reinstall of 2026-09-03 emptied `/var/lib/disk-manager`, and `outputs/2026-08-22/SUMMARY.md`
is the only record._

The stages are in the file header at `modules/features/storage/disk-manager/restore-test.sh`.
Stage 0 is the one worth knowing about here: before touching B2, it builds a throwaway local
repository and re-proves that `restic restore --include` still needs the escaping
`disk-manager restore` applies. That assumption cost 960 unrestorable files once; it is
checked on every run now, for a second and no egress.

**This document is the argument; `outputs/2026-08-22/SUMMARY.md` is the result.** One rule
now holds across the repository: **raw output lives with the tool that made it, under
`/var/lib/<app>/`, and only a path-free summary is committed.** A run's artifacts are a list
of real files — client directories, mail trees, personal archives — and there is no version
of them that belongs in a configuration repository.

That rule was arrived at the hard way, twice. This run's artifacts were committed here by
hand, sample lists and all, before anyone noticed they named clients; they were then removed
from the tree, and they remain in the history of commit `fca23ea`. The first repair was a
`.gitignore` copied from `subsystems/security/outputs/`, which hid the files from git while
leaving 37 MB of scan findings sitting inside the repository directory. Both ignore files are
gone now: nothing untracked is placed there to need ignoring.
