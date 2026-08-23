# 2026-08-22 restore test: 211 passed, 0 failed

The run that closed the gate on Phase 3. Both B2 repositories were proven restorable, and
the vault's deep verify ran for the first time. Produced by `../../tools/restore-test.sh`
with `DEEP=50G`; this directory holds evidence, not conclusions. The conclusions, and the
four bugs the day found, are in `../../2026-08-22_restore-test.md`.

| | hdd1 (vault) | ssd1 |
|---|---|---|
| Snapshot | `a1cd9a48`, 2026-08-22 03:59:59 | `7fd41383`, 2026-08-22 20:04:37 |
| Files in the snapshot | 151,841 | 342,076 |
| Structure check | clean, 31s | clean, 23s |
| Files sampled and sha256'd | 45 (10 with glob metacharacters) | 158 (9 with glob metacharacters) |
| Subtree diffed recursively | 316 files, identical | 395 files, identical |
| Read back through `restic mount` | identical | identical |
| Deep verify | **50G clean, 579s** | **50G clean, 566s** |
| Restore egress | ~5,193 MiB | ~6,098 MiB |

Four skips, all on `ssd1` and all correct: `.zsh_history`, `.claude.json`,
`AlternateServices.bin` and `Inbox.msf` had changed on disk between the snapshot and the
comparison. A file edited after the backup is not a backup failure, so the harness reports
it as a skip with both timestamps rather than as a hash mismatch.

## What each file is

Stages are numbered in execution order, so reading a repository's directory replays the run.

| | |
|---|---|
| `00-run-log.txt` | the whole console log, both repositories, in order |
| `<repo>/00-structure-check.txt` | `restic check` - every index, tree and pack reference resolves |
| `<repo>/01-samples.tsv` | exactly which files were tested, their size, and whether the path carries a glob metacharacter |
| `<repo>/02-cli-restore.txt` | the first sample, pulled through `disk-manager restore` rather than raw restic, so the documented operator path is what was tested |
| `<repo>/03-sampled-restores.txt` | the remaining sampled restores, `--verify` on |
| `<repo>/04-subtree-restore.txt` | one whole directory restored |
| `<repo>/05-subtree-diff.txt` | `diff -r` of that directory against the live tree. **Empty is the pass.** |
| `<repo>/06-mount-read.txt` | `restic mount`, the mechanism behind `disk-manager browse` |
| `<repo>/07-unlock.txt` | stale locks removed before the deep verify |
| `<repo>/08-deep-verify.txt` | `restic check --read-data-subset=50G` |

The snapshot inventories the sampler draws from are 31 MB and 69 MB and are not kept: they
are regenerable from the repository in minutes and say nothing a commit should carry.

## The two lines worth reading

`hdd1/07-unlock.txt`:

```
successfully removed 1 locks
```

That lock was created 2026-08-21 17:41 by the initial upload and outlived the process by a
day. It is why the vault's monthly deep verify had never once run: `check` needs an
exclusive lock, waited its hour, and gave up. Backups were never affected, because they
take a shared lock. `ssd1/07-unlock.txt` is empty; that repository had no stale lock.

`hdd1/01-samples.tsv`, the `meta` rows. Ten of the vault's forty-five samples carry `[`,
`]`, `*` or `?`. Every one of them failed on the afternoon run and passes here, which is
what proves the escaping fix against the real archive rather than against a synthetic one.
