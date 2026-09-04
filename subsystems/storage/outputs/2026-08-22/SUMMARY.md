# Restore test, 2026-08-22: 211 passed, 0 failed

The run that closed the gate on Phase 3 (`../../2026-08-22_restore-test.md`). Both B2
repositories proven restorable end to end, and the vault's deep verify run for the first
time. Produced by `disk-manager restore-test --deep 50G`.

**Path-free by design.** A restore test's raw output is, by its nature, a list of real files
that were read back — client directories, mail trees, personal archives. It does not live in
this repository at all: it is in `/var/lib/disk-manager/restore-test/`, with the tool that
made it. This summary is the committed record. Counts, verdicts, timings and error totals
are safe; paths are not. _2026-09-04: that directory is empty since the root reinstall of
2026-09-03, so this summary is now the only record of the run._

## Result

| | hdd1 (vault) | ssd1 |
|---|---|---|
| Snapshot | `a1cd9a48`, 2026-08-22 03:59:59 | `7fd41383`, 2026-08-22 20:04:37 |
| Files in the snapshot | 151,841 | 342,076 |
| Structure (`restic check`) | clean, 31s | clean, 23s |
| Files restored and sha256'd against the live original | 45 | 158 |
| — of those, names carrying `[ ] * ?` | 10 | 9 |
| Subtree restored and diffed recursively | 316 files, identical | 395 files, identical |
| Largest file stream-verified through `restic dump` | pass | pass |
| Read back through `restic mount` | identical | identical |
| Deep verify, `--read-data-subset=50G` | **clean, 579s** | **clean, 566s** |
| Restore egress | ~5,193 MiB | ~6,098 MiB |

Four skips, all `ssd1`, all correct: a shell history, an editor state file, a browser cache
and a mail index had changed on disk between the snapshot and the comparison. A file edited
after a backup is not a backup failure, so the harness reports it as a skip carrying both
timestamps rather than as a hash mismatch.

## The two results worth keeping

**The vault's deep verify ran at all.** It never had. A lock created 2026-08-21 17:41 by the
initial upload was still in the bucket with its process a day dead, and `restic check` needs
an exclusive lock, so the monthly timer waited out its hour and gave up. Backups were
unaffected throughout — they take a shared lock — which is precisely why nothing noticed. One
lock was removed and the verify then completed clean.

**Every bracketed name passed.** Ten of the vault's forty-five samples carry a glob
metacharacter. All ten failed on an earlier run that day and all ten pass here, which is what
proves the escaping fix against the real archive rather than against a synthetic one. 960
files across the two repositories are in that class and none of them could previously be
restored through the documented operator path.

## Reproducing

```
sudo disk-manager restore-test --deep 50G
sudo disk-manager restore-tests      # every run, with its verdict
```

Artifacts land in `/var/lib/disk-manager/restore-test/<stamp>/`, pruned to the last few runs.
This directory holds the committed record of a landmark run, not the tool's working output.
Reproducing needs restic on: it is off by decision since 2026-09-02 (the handoff notes).
