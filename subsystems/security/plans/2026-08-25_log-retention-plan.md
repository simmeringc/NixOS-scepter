# 2026-08-25_log-retention-plan.md: keeping the whole record, for decades

_Snapshot: 2026-08-25. Status: **PLANNED, Phase 1 building.** Occasion: the 2026-08-24
breach sweep needed TMOG's execution history from two days earlier and very nearly did not
have it. Subject: what the machine records about itself, how long that survives, and where
it lives. Owns `log-archive.nix`; amends `auditd.nix`._

## The problem, stated once

The machine records everything it runs. It then throws it away within days.

| Recorder | Budget | Span it bought |
|---|---|---|
| laurel (enriched JSON, one record per event) | 6.1 GB | **37 hours** |
| journald's own audit copy (fragmented, ~6 entries per event) | ~3.3 GB of a 4 GB cap | ~95 hours |

TMOG ran 2026-08-22 16:35. By the time the question was asked on 2026-08-24, **laurel had
already deleted it.** The investigation succeeded on journald's thinner copy alone. The
better recorder had the shorter memory, which is the whole bug.

## What was measured, not assumed

Everything below comes from the running system on 2026-08-24 and 2026-08-25.

- **Rate.** 51,437 execve events/hour. laurel writes 165 MB/hour (2.38 KB per event,
  measured as 62 MB / 26,221 events). The journal's audit share is ~35 MB/hour.
- **Compression.** laurel's JSON is repeated keys, which compressors eat:

  | Level | Ratio | Time per 62 MB |
  |---|---|---|
  | zstd -3 | 41.5x | 0.05 s |
  | **zstd -12** | **55.3x** | **0.06 s** |
  | zstd -19 | 59.8x | 3.31 s |

  `-12` is free next to `-3` and 33% smaller. `-19` costs 3.5 minutes per day for another
  8%. **`-12` is the setting.**
- **Journald files compress only 5.8x** — they are already internally compressed and carry
  per-entry binary overhead.

**The consequence that decides the architecture:** compressed, laurel costs **4.0 MB/hour**
against the journal's **6.0 MB/hour** for the same events. The verbose recorder is the
*cheaper* one to keep, and the richer one. laurel wins outright; the journal's audit copy is
the redundant half.

## Target

One complete day per file, compressed, in year/month folders, kept effectively forever.

```
/mnt/hdd-1/logs/
  audit/2026/08/2026-08-25.jsonl.zst
  journal/2026/08/2026-08-25.export.zst
```

| | Per day | Per year |
|---|---|---|
| audit (laurel) | 72 MB | 26 GB |
| journal (once audit is out of it) | 33 MB | 12 GB |
| **total** | **105 MB** | **38 GB** |

At B2's $6.95/TB/month, one terabyte is about **26 years** of complete system history for
about **$7/month at the far end**, and cents for the first decade. The vault's restic job
(`hdd1`) already carries `prune = [ ]` deliberately, so it is append-only by design — which
is exactly log semantics, and means a day, once uploaded, is permanent.

## Decisions taken 2026-08-25

1. **7 days live on the SSD** (~28 GB), then archived. Covers the observed
   notice-it-later gap and gives the archiver a week of slack if the HDD is offline.
2. **Both streams archived.** Once audit leaves the journal, the journal stops being a
   duplicate and becomes the only record of service starts, crashes and boots — which
   laurel structurally cannot answer, because it only sees process execution.
3. **A CLI verb** (`security-manager logs`) spanning live and archived days, because an
   archive that is awkward to search is an archive nobody reads.
4. **Upload everything to B2, unscrubbed.** laurel captures only `LD_LIBRARY_PATH` from
   environments, so the exposure is argv. The discipline this implies: never pass a secret
   as a command-line argument. A scrubber was rejected — one that misfires silently damages
   the forensic record, which is worse than the exposure it prevents.

## Execution

**Phase 1 (coverage only increases; nothing is removed).**

1. `auditd.nix`: laurel `rotateSize` 64 MB → 256 MB, `generations` 96 → 112. That is
   28.7 GB ≈ 7.2 days at the measured rate.
2. New `log-archive.nix`: a nightly 03:00 timer that takes the *previous complete day*,
   splits events by their own timestamps, compresses at `-12`, and writes one file per day
   per stream. Idempotent (skips a day already written), and a no-op when the vault is not
   mounted. It runs at 03:00 so the day lands before restic's 03:30 `hdd1` run and ships to
   B2 the same night.
3. Verify: a real day appears, decompresses, and contains the expected span.

**Phase 2 (only after Phase 1 is proven to hold days).**

4. Stop journald's audit copy. Verify laurel is unaffected — mechanically it must be, since
   auditd owns the audit socket and pipes laurel on stdin (laurel runs as auditd's child),
   while journald holds an independent subscription (`_TRANSPORT=audit`) — but verify by
   measurement, not by that reasoning.
5. **Check whether auditd writes its own third copy** at `/var/log/audit/audit.log`. The
   config names no `write_logs`, and the directory is root-only, so this is unresolved.
   `sudo ls -la /var/log/audit/`. If it is writing, kill it: laurel is the archive.
6. Raise the journal cap now that it is no longer flooded. ~190 MB/day of real service logs
   against 8 GB is about six weeks live.

**Phase 3.** `security-manager logs --since <date> [--until] [--grep] [--stream]`.

**Sidecar, unrelated but found in the same sweep.** The `ld_preload` osquery query selects a
`name` column that `process_envs` does not have, so it has errored every hour since it was
written and has never checked anything. Differential logging makes a silently failing query
look exactly like a passing one. Drop `name` from the SELECT.

## The ordering, and why it is not negotiable

Phase 2 before Phase 1 would have left the machine with *less* history than it had on
2026-08-24: laurel's window was 37 hours and the journal's copy was the only thing that
reached back to TMOG. Grow the good recorder and prove the archive first; retire the
duplicate second. This document exists partly to record that the reverse order was proposed
and was wrong.

## Limits

Compression ratios are measured on this machine's own event mix and will drift with
workload; re-measure before trusting the per-year figures. The archive inherits the trust
of the host that writes it — nothing here defends against a root attacker rewriting a day
and its backup together, and no tamper-evidence was added, on the reasoning that a hash
manifest the same root can rewrite is theater. The window this buys is long, not infinite:
it answers "what ran, and when", never "what was in that file".
