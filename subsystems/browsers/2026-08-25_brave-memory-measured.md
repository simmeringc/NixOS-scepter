# 2026-08-25_brave-memory-measured.md: the memory stack under a real 105-tab session

_Snapshot: 2026-08-25. Status: **measured, and the result split the stack — the D-Bus
monitor works and `InfiniteTabsFreezing` was inert and has been removed. Chrome uninstalled
the same day.** Subject: `base/low-memory-monitor/`, `browsers/brave.nix`,
`base/earlyoom.nix`. Corrects the verdict in `2026-08-23_chrome-memory-management.md`._

Everything written about this stack before today was theory. The daemon had run for two days
without once crossing its own threshold, so nothing had been observed under load. This is the
first time it was.

## Why the earlier measurements were worthless

A first attempt measured 13 renderers, 3.25 GiB, and near-zero background CPU, and concluded
there was nothing to optimise. **The session was 10 tabs.** Startup had been set to the New
Tab page and Brave had been restarted several times that day, so the heavy session was never
restored and the machine was nowhere near the condition the stack exists for.

The lesson generalises past this file: **measuring a system outside the state it was built
for produces confident numbers about nothing.** The re-test restored 105 tabs first.

## Method

`MemAvailable`, swap, per-renderer CPU jiffies and RSS sampled from `/proc` every 5s across
the whole session, plus 2s-resolution CPU sampling across all renderers for the freezing
question. Journal read for daemon transitions and earlyoom actions. No synthetic signals —
the pressure was real, produced by restoring the session.

## Result 1: the D-Bus monitor works

**It fired, for the first time ever.**

```
15:12:26  level 0 -> 100   (MemAvailable 14.7%, PSI some avg10 14.6)   <- first ever
15:14:07  level 100 -> 50  (15.7%, PSI 2.8)
15:14:12  level 50 -> 100  (14.5%, PSI 2.0)
...  seventeen transitions in the following half hour, oscillating around the 15% rung
```

| | |
| --- | --- |
| Peak load | 147 renderers, **30.03 GiB** Brave RSS, availability down to **11.1%** |
| Response | Brave RSS **27.8 → 22.7 GiB**, renderer count flat at ~125 |
| Settled | 126 renderers, ~24.9 GiB, oscillating 12–16% available |
| Casualties | none: no earlyoom action, no kernel OOM, no lost tabs |

**Renderer count staying flat is what makes this conclusive.** 5 GiB came back without a
single tab dying, so it is a cache purge and cannot be discarding. That is three times the
1.5 GiB measured on Chrome in the earlier record.

**The number worth keeping is PSI, not the GiB.** `some avg10` was **14.6** at the first
firing — the machine genuinely stalling on allocation — and **0.0** afterwards at unchanged
availability. The purge converted a stalling system into a non-stalling one without giving
back headroom. That is what the human actually feels, and it is a better metric than the
footprint.

This also resolves a discrepancy flagged in the older record, where a 1.5 GiB PSS drop was
reported alongside a 15-point availability swing that did not reconcile. Here both effects
are visible separately: RSS fell 5 GiB *and* swap fell 19.6 → 17.2 GiB.

### What it still does not do

It does not discard tabs, and that remains Chromium's doing rather than a fault here.
`UrgentPageDiscardingPolicy::OnReleaseMemory` is gated behind a MemoryConsumer limit that
nothing on Linux drives from system pressure; the discarder is stranded mid-migration. When
Chromium finishes that migration, discarding begins working through this same wiring with no
change on this side.

### Cost

The daemon re-emits every `--interval` (5s) while above threshold, so a session parked at 14%
keeps Brave under a *continuous* CRITICAL notification rather than a one-shot, and its caches
repeatedly purged. RSS stayed flat at ~24.9 GiB rather than sawtoothing, and PSI stayed at
0.0, so this is not showing up as stalling — but it is ongoing re-fetch and re-decode work.

## Result 2: `InfiniteTabsFreezing` was inert, and is removed

With `num_protected_tabs=5`, a working freeze policy predicts ~5 renderers active and the
rest near-silent. Measured twice, the second time after 20 minutes of settling to rule out
the 5-minute `freezing_visible_protection_time` / `freezing_audio_protection_time` windows:

| | 5 min after restore | ~30 min settled |
| --- | --- | --- |
| Renderers | 136 | 127 |
| **Silent for the whole window** | **1** | **2** |
| Total renderer CPU | 162.5s (54% of a core) | 78.6s (26% of a core) |
| **Burst gaps at 60–69s** | **1.4%** | **2.0%** |

Two silent renderers out of 127, where ~120 were predicted. And **no 60-second mode in the
burst-gap distribution** — Chromium randomises each browsing instance's thaw phase, so a
working freeze would put a clear spike in that bucket across the population. The histogram is
a smooth exponential decay dominated by 0–9s gaps, which is ordinary page timers.

**The flag was verifiably on the running process's command line**, so this is not the
accepted-but-ignored shape. The feature was being requested and was either not taking effect
or finding every tab ineligible. Removed 2026-08-25. Do not re-add without re-measuring.

Two corollaries:

- **A worry recorded earlier dissolves.** The concern was that the 60s thaw clears the
  discard-on-growth baseline on the same 60s cadence the measurement runs on, suppressing
  `kDiscardFrozenBrowsingInstancesWithGrowingPMF`. Nothing freezes, so there is no baseline
  to clear, and removing the flag is behaviourally neutral.
- **Background CPU at scale is real and unaddressed**: 26% of a core, continuously, from
  idle tabs. Nothing in the stack currently touches it.

## Result 3: renderer churn is restore churn, not discarding

79 renderers died during the observation window, which looked like discarding until the
timing was checked. **All of it clusters in the t=75–90s restore window** (one 5s sample
recorded 58 deaths and 35 births) — Chromium spawning renderers speculatively and
consolidating as 105 tabs load. After t=90 churn drops to 1–2 at a time with births
balancing deaths, which is ordinary navigation. No kernel OOM, no earlyoom action.

Memory Saver could not be evaluated: its discard floor is two hours and the window was 37
minutes. Renderer count was flat at 126 throughout.

## What the stack is now

| Layer | Verdict |
| --- | --- |
| zram (150% of RAM), 32 GiB encrypted swap | untested here, system-level, kept |
| earlyoom (4% mem / 10% swap free) | never fired, kept as the backstop |
| `low-memory-monitor` + `LinuxLowMemoryMonitor:critical_level/100` | **works, measured, kept** |
| `InfiniteTabsFreezing` | **inert, removed** |
| Memory Saver at Maximum | Brave's own, set by hand, not yet evaluable |

The instinct going in was to delete the whole external stack as unevidenced guesswork. That
would have thrown out the one piece that turned out to work and kept nothing that mattered.
Half of it was load-carrying and half was decoration, and only measurement separated them.

## Open

- Memory Saver's two-hour discard behaviour has never been observed. Needs a session left
  running longer than that.
- 26% of a core of background tab CPU is unaddressed now that freezing is gone. No mechanism
  currently proposed; noted rather than actioned.
- The continuous-CRITICAL cost above has not been measured as a user-visible effect.
