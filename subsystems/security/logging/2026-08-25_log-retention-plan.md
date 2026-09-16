# 2026-08-25_log-retention-plan.md: keeping the whole record, for decades

_Snapshot: 2026-08-25. Status: **Phase 1 LIVE, VERIFIED ON THE RUNNING SYSTEM, AND PROVEN ACROSS A REBOOT.** The
nightly archiver ran for real against the vault (6 archives, 9.8s, `Result=success`), the
raw auditd log is confirmed stopped by measurement, and 99 GB is back. Occasion: the
2026-08-24 breach sweep needed TMOG's execution history from two days earlier and very
nearly did not have it. Subject: what the machine records about itself, how long that
survives, and where it lives. Owns `log-archive.nix`; amends `auditd.nix` and
`osquery.nix`._

## Activating it took more than a rebuild, and that is the lesson

The rebuild wrote both config files correctly and **neither daemon read them.** For an hour
afterwards `/etc/audit/auditd.conf` said `write_logs = no` while auditd kept writing its own
log at 8.5 GB/day, and `/etc/laurel/config.toml` said 256 MB while LAUREL kept rotating at
64. No error, no warning; `systemctl cat` and `nix eval` both agreed with the config and
both were blind to it. This was reported as done on the strength of the generated config,
and the user's own `sudo ls -la` is what showed the file had refilled to 102 MB.

Verify by EFFECT, not by config readback — `stat` the file twice twenty seconds apart:

```sh
A=$(stat -c %s /var/log/audit/audit.log); sleep 20; B=$(stat -c %s /var/log/audit/audit.log)
echo "grew $((B-A)) bytes"     # 0 = the setting is actually live
```

What made each one live, neither of which a rebuild does:

- **auditd**: `pkill -HUP auditd`. auditd(8) — "causes auditd to reconfigure... re-reads
  the configuration file". Confirmed: growth went to 0 bytes in 20s.
- **LAUREL**: SIGHUP to auditd does NOT reload its plugins. `pkill -x -e -KILL laurel`
  instead, and the dispatcher respawns it on the new config (`max_restarts`, default 10).
  Costs a few seconds of dropped audit events; the journal keeps recording across the
  gap. SIGKILL, not SIGTERM: plain `pkill -x laurel` worked on 2026-08-25 but was
  ignored outright on 2026-08-30 (same PID, untouched, twice) — the plugin masks or
  outlives TERM under the dispatcher, so send the signal it cannot ignore and let `-e`
  prove the kill happened.

Suspect this class whenever a unit carries `RefuseManualStop=yes` — that is precisely the
set systemd will not restart during activation, and therefore the set where a rebuild is
silently a no-op. auditd carries it deliberately, because a restart is a gap in the record.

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
/mnt/hdd-1/nixos-files/nixos-logs/
  audit/2026/08/2026-08-25.jsonl.zst
  audit-raw/2026-08-08_to_2026-08-25_raw-auditd.log.zst
  journal/2026/08/2026-08-25.export.zst
```

_Amended 2026-09-04: the archive is `~/nixos-logs` on the root SSD (the vault keeps the
days before 2026-09-03), and the three network collectors file together under
`network/` because they are one subject: `network/flows/` (conntrack, was `network/`),
`network/attribution/` and `network/connect/`, each in the same year/month layout.
The existing days on both drives were moved into that shape the same day._

Scoped under a top-level directory named for the HOST (`nixos-logs`, beside `nixos/`, which
since 2026-09-02 is a checkout of this repo; an archive must never sit inside a working
tree, where one `git clean` deletes it). The vault's other top-level entries
(`movies`, `photos-videos`, `business`) are content this machine merely stores; these are a
record of the machine itself, and if a second machine ever archives here its logs must not
merge into these. `nixos` is the hostname, lowercase per the repo's naming rule — it names
this box, not the NixOS project.

Projected at 105 MB/day when this was written. **Superseded by measurement from the first
real archive run, 2026-08-25** — one complete day (2026-08-24, itself a heavy day of
scanning) came out at:

| | Raw | Archived | Ratio |
|---|---|---|---|
| audit (laurel), 1,167,831 events | 2,871 MB | **49 MB** | 58.6x |
| journal, non-audit only | ~99 MB | **~1 MB** | 24.5x |
| **total per day** | | **~50 MB** | |

So **~18 GB/year**, and at B2's $6.95/TB/month one terabyte is about **56 years** of
complete system history — roughly double the original estimate, because both streams
compress better than the sample predicted. The vault's restic job (`hdd1`) already carries
`prune = [ ]` deliberately, so it is append-only by design — which is exactly log
semantics, and means a day, once uploaded, is permanent.

The projection was wrong in the safe direction, but it was wrong: the 165 MB/hour figure
came from dividing LAUREL's 6.1 GB budget by its 37-hour span, and that span included the
heaviest scanning hours of the sweep. A complete day measures 120 MB/hour. Prefer the
archive's own numbers to any rate derived from window arithmetic.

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

**Phase 1 — DONE 2026-08-25, every step verified on the running system.**

1. `auditd.nix`: laurel `rotateSize` 64 MB → 256 MB, `generations` 96 → 112. That is
   28.7 GB ≈ 7.2 days at the measured rate. **Live**: the current file passed 72 MB without
   rotating, where the old setting cut at exactly 64,000,000.
2. New `log-archive.nix`: a nightly 03:00 timer that takes the *previous complete day*,
   splits events by their own timestamps, compresses at `-12`, and writes one file per day
   per stream. Idempotent (skips a day already written), and a no-op when the vault is not
   mounted. It runs at 03:00 so the day lands before restic's 03:30 `hdd1` run and ships to
   B2 the same night.
3. Verify: a real day appears, decompresses, and contains the expected span. **Done** — see
   the verification table above.
4. `security-manager logs` reads both tiers, resolving the seam itself. **Live.**
5. Archive scoped to `/mnt/hdd-1/nixos/logs`, under a top-level directory named for the
   host rather than sitting at the vault root beside `movies` and `business`. **Moved.**
   Moved again 2026-09-03 to `/mnt/hdd-1/nixos-logs` (and `nixos-logs/` on the T7) once
   `nixos/` became a repo checkout, and later that day under `nixos-files/`, the one
   top-level folder on each drive for everything of this machine's; the archiver default
   and the suite fallback follow.

**Proven durable, 2026-08-25 21:53.** The machine rebooted, and everything above was
applied by signal beforehand (`pkill -HUP auditd`, `pkill -x laurel`) — which is runtime
state, so a cold boot re-reading the same files from scratch is what proves it holds. It
does. auditd came up as pid 882 with LAUREL as its child on 889, the raw log measured
`grew 0 bytes in 20s`, and LAUREL passed 68 MB without rotating where the old setting cut
at exactly 64,000,000. Note the asymmetry that made the earlier failure possible: a cold
start *cannot* exhibit it, because a starting daemon has no prior config to keep using.
The signal path is the fragile one; the boot path was never in doubt, only unverified.

**The live window fills in over about a week, and that is expected.** Immediately after the
reboot LAUREL held 100 generations spanning ~2 days, not the 7 the new budget buys: 98 of
those files are 64 MB generations written before the change, so the stored bytes (6.3 GB)
still reflect the old budget. The window grows by roughly a day per day as those cycle out
and are replaced at 256 MB, reaching the cap around 2026-08-30. Nothing is lost in the
meantime — every completed day older than the window is already permanent on the vault.

**Phase 2 (only after Phase 1 is proven to hold days).**

4. Stop journald's audit copy. Verify laurel is unaffected — mechanically it must be, since
   auditd owns the audit socket and pipes laurel on stdin (laurel runs as auditd's child),
   while journald holds an independent subscription (`_TRANSPORT=audit`) — but verify by
   measurement, not by that reasoning.
5. ~~**Check whether auditd writes its own third copy** at `/var/log/audit/audit.log`. The
   config names no `write_logs`, and the directory is root-only, so this is unresolved.
   `sudo ls -la /var/log/audit/`. If it is writing, kill it: laurel is the archive.~~
   Resolved the same day: it was writing one (the 98.7 GiB log this document opens with),
   and `security.auditd.settings.write_logs = false` in `auditd.nix` stopped it.
6. Raise the journal cap now that it is no longer flooded. ~190 MB/day of real service logs
   against 8 GB is about six weeks live.

**Phase 3. DONE.** `security-manager logs --since <date> [--until] [--grep] [--stream]
[--list]` exists (`suite.sh`); Stage 9 of the breach sweep reads through it.

**Sidecar, unrelated but found in the same sweep.** The `ld_preload` osquery query selects a
`name` column that `process_envs` does not have, so it has errored every hour since it was
written and has never checked anything. Differential logging makes a silently failing query
look exactly like a passing one. Drop `name` from the SELECT.

## Verified on the running system, 2026-08-25

Every claim below was measured, not inferred from configuration.

| Claim | Evidence |
|---|---|
| Raw auditd log stopped | `grew 0 bytes in 20s` after `pkill -HUP auditd`; had been 1,965,497 bytes/20s (8.5 GB/day) |
| 99 GB reclaimed | root filesystem 56% → 45%, 485 GiB free, held after truncate |
| 17 days of raw history preserved | 98.9 GiB → 2.34 GiB (42x), `zstd -t` passed before anything was truncated |
| Archiver works on real hardware | `Result=success`, 6 archives, 9.8s wall clock, 7.2 GB read |
| Correct layout | `audit/2026/08/2026-08-24.jsonl.zst`, `journal/2026/08/…` on the vault |
| Exact day boundaries | complete day runs `00:00:00.020` → `23:59:59.976` |
| Idempotent | second run: `placed 0 archive(s)` |
| Survives a vault outage | 5 archives staged with the destination unreachable, all 5 placed when it returned |
| Reader spans both tiers | `security-manager logs --since 2026-08-24 --grep tmog` returns 564 events from the archive |
| `ld_preload` query fixed | last error 18:01:13, osqueryd restarted 18:08:30, none since |
| Durable across a reboot | boot 2026-08-25 21:53: raw log `grew 0 bytes in 20s`, LAUREL unrotated at 68 MB on the 256 MB setting, archiver timer armed for 03:01 |

**The archive is already doing its job.** 2026-08-23 archived as 392 MB, where a test run
hours earlier had captured 453 MB of the same day: LAUREL deleted 60 MB in between, and
that day is now permanently archived incomplete. Not a fault — a measurement of exactly what
was being lost every day before this existed.

## Two bugs found by reviewing this work, both false-negative shaped

Recorded because they share a shape with the `ld_preload` bug this same plan fixes: a check
that answers "nothing found" when the truth is "nothing was checked".

1. **`--list` claimed live coverage it did not have.** When a day was not archived it fell
   through to `live` without testing whether the live window reached that far, so a day
   predating both tiers returned nothing and read as a quiet day. Now reports `gone`, and
   2026-08-22 audit correctly does.
2. **Day arithmetic broke across DST.** The reader advanced by adding 86,400 seconds. A local
   day is 23 or 25 hours at a transition, so 2026-11-01 + 86400 lands at 23:00 the same
   date — one hour misattributed and the date emitted twice. Fixed by asking `date` for the
   next midnight. The Python archiver was already safe: it does calendar arithmetic on
   `date` objects, never on seconds.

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

## 2026-08-30 addendum: the live window becomes headroom

The "7 days live" number above is superseded. With the archive proven (every completed
day landing on the vault and readable through `security-manager logs`), the SSD window
stopped being retention and became slack over the one thing only it holds: today, until
the 03:01 run. `laurel.generations` went 112 -> 56 (~28 GB -> ~14 GB) and the 85
rotations whose days were already archived were deleted, returning ~20 GB. 28 was tried
first the same day and raised, because a quiet today fits in 7 GB but a
process-spawning storm or a night with the vault absent does not, and the window must
cover both at once. The sizing rule the option carries is unchanged — measure, never
feel — and the TMOG lesson stands with one word moved: the recorder whose window has to
outlast noticing a problem is now the vault's, not the SSD's.

The occasion is worth its line: the consolidated System Settings window resurrected a
long-broken security surface whose events collector grepped every LAUREL rotation per
poll, 27 GB at a time on an 8-second cadence. The collector now caches needles from
immutable rotations and greps only the live file (~0.1s steady); the poll moved to 45s.
The recorder's own volume was the first casualty of the recorder's own reader.

_2026-09-02: generations went 56 -> 256 (64 GB). With the vault parked and the archive
off, the SSD window was the only window again, so it was sized as retention: two weeks at
the measured busy rate of 58 generations over three days (the host comment in
`modules/hosts/nixos-scepter.nix`). It stays at 256 after the archive's move to the SSD._

## Amendment 2026-09-03: the archive moved to the root SSD

The vault stopped automounting when the machine was parked (by decision), so the archive
was switched off on 2026-09-02 rather than left waiting for a disk. After the reinstall it
is on again, at `~/nixos-logs` on the encrypted root SSD: the module default, the suite's
fallback, and the host all say so, and a tmpfiles rule gives the directory to the user so
the root-run archiver's output reads like any folder in home. The 3.3 GB written to the
vault before the move stays where it is, under `nixos-files/nixos-logs`, in the never-pruned
hdd1 job. New days are local only: restic has been off since the parking and stays off
by decision (2026-09-03, "not in daily use, finishing the production build"). With it
back on, the hourly ssd1 job would carry the folder to B2, pruning a deleted file after
ninety days. Nothing deletes archives, so the record is as long as the SSD holds it.
