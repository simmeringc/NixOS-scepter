# 2026-08-23_chrome-memory-management.md: what Chrome will and will not reclaim on Linux

_Snapshot: 2026-08-23. Status: **SUPERSEDED IN PART, 2026-08-25. Chrome is uninstalled and
`browsers/chrome.nix` is deleted, but every engine-level finding here transferred to Brave
unchanged — same Chromium build. Two verdicts below were overturned by measurement: see
`2026-08-25_brave-memory-measured.md`.** Subject: `base/low-memory-monitor/`,
`browsers/brave.nix`. Sibling record: `memory-management/` holds the ladder this joins._

## Two verdicts here were wrong, and one was right for the wrong reason

Read this before trusting anything below.

1. **"The D-Bus hook, and why it did not deliver" undersells it to the point of being
   misleading.** The heading is true only of tab discarding. Measured under a real 105-tab
   session on 2026-08-25, the hook shed **5 GiB with renderer count flat** and took PSI
   `some avg10` from **14.6 to 0.0** at unchanged availability — the machine went from
   genuinely stalling to not stalling. It is the piece of the stack that works.
2. **The 1.5 GiB / 7.8%→22.7% pair reported below does not reconcile**, and that was never
   caught. The re-measurement shows why: RSS and swap move separately, and both have to be
   counted. Treat the numbers below as the browser-footprint half only.
3. **`InfiniteTabsFreezing` was adopted here on reasoning alone and is now removed**, having
   been measured inert: 2 of 127 renderers silent where ~120 were predicted, and no
   60-second thaw cadence anywhere in the population.

The engine-level findings — what is compiled out on Linux, the stranded discarder, the
freeze-exemption list — were all read from the binary and all still stand.

## The problem

Browsing here runs to well over a hundred tabs at once. On 2026-08-23 that was 134 live
renderers holding **17.0 GiB PSS** on a 30 GiB machine, with 3.6 GiB available and 7.5 GiB
already paged to swap. Chrome was two thirds of all memory in use, and Memory Saver had
never been configured, so it sat at the unmanaged default and discarded essentially
nothing.

## The one distinction the whole subject turns on

**Freezing suspends a tab. Discarding frees it.** Everything below is downstream of this
and it is easy to get wrong, because both are described as "sleeping a tab".

| | Freezing | Discarding |
|---|---|---|
| Renderer process | stays alive | killed |
| DOM and JS heap | **stay resident** | freed |
| Typical cost after | ~126 MiB, measured here | ~0 |
| Returning to the tab | instant, no reload | full reload from network |
| Unsaved form input | kept | **lost** |
| Tab strip | unchanged | unchanged, reloads on click |

A frozen tab is a *quiet* tab, not a small one. Freezing buys CPU and battery and drops
caches; only discarding returns the page. At a hundred tabs the memory is the pages, so
only discarding moves the number.

## What Chrome cannot do on Linux

This is the expensive finding and the reason this file exists. Chrome ships a tab discarder
that runs on memory pressure, `kUrgentPageDiscarding`, and it is **enabled by default**. It
never fires on desktop Linux. Every path that could tell it there is pressure is compiled
out:

| Mechanism | Status on Linux | Where |
|---|---|---|
| `TotalMemoryLimitMb` policy | Windows and Mac only | Chrome Enterprise policy list |
| `DiscardOnCommitLimit` | body inside `#if BUILDFLAG(IS_WIN)` | `urgent_page_discarding_policy.cc` |
| `SustainedPMUrgentDiscarding` | `IsMemoryPressure()` is `#if IS_WIN`, else `return false` | `sustained_memory_pressure_evaluator.cc` |
| `InfiniteTabsFreezingOnMemoryPressure` | `#if BUILDFLAG(IS_WIN)` | `freezing_policy.cc` |
| Platform pressure evaluator | `return nullptr` for Linux | `system_memory_pressure_evaluator.cc` |

The pattern is consistent: memory-driven tab management is implemented for Windows and Mac
and left unwired on Linux.

**The idle timer is also a floor, not a setting.** Memory Saver's aggressiveness maps to a
duration in a compile-time `switch` in `memory_saver_mode_policy.cc`: conservative 6 hours,
medium 4, aggressive 2. There is no parameter, no policy and no preference below 2 hours.
There *is* a preference named
`performance_tuning.high_efficiency_mode.time_before_discard_in_minutes` that looks exactly
like the knob one wants; it is dead code, with no callers outside `prefs.cc`.

## The D-Bus hook, and why it did not deliver

One door is left open. `chrome_browser_main_linux.cc` will install a
`DbusMemoryPressureEvaluatorLinux` when started with
`--enable-features=LinuxLowMemoryMonitor`, subscribing to
`org.freedesktop.LowMemoryMonitor` on the system bus (falling back to
`org.freedesktop.portal.MemoryMonitor` on the session bus). Nothing on this machine
published that interface and freedesktop's `low-memory-monitor` is not in nixpkgs, so
`base/low-memory-monitor/` was written to publish it.

**It works, and it does not cause tab discarding.** Verified by sending level 255
continuously for four minutes: zero tabs discarded, renderer count went 143 → 148.

The gate is `UrgentPageDiscardingPolicy::OnReleaseMemory`, which returns unless
`memory_limit() == 0` (`kCriticalMemoryPressureThreshold` is 0). That `memory_limit()`
belongs to Chrome's newer **MemoryConsumer** framework, whose limits are set by
`MemoryCoordinatorPolicy` instances. The pressure-to-limit mapping does exist,
`GetMemoryLimitForMemoryPressureLevel`, but its only caller is
`MemoryPressureListener::GetMemoryLimit()` — the *legacy* API. The discarder has migrated
off that API and nothing on Linux drives a consumer's limit from system pressure. The
discarder is stranded mid-migration.

**What the daemon does deliver** is real but smaller: Chrome's legacy pressure listener is
still wired, so the signal triggers a cache purge across every renderer. Measured, at the
moment level 255 first went out at 7.8% available: Chrome PSS fell **1.5 GiB** and system
availability went **7.8% → 22.7%** within seconds. That is an on-demand safety valve
nothing else on the machine provides. It is not tab reaping.

It is kept for that, and because when Chrome finishes the MemoryConsumer migration the
discarding begins working with no change here.

## What actually reclaimed the memory

`InfiniteTabsFreezing` (a launch flag; there is no policy for it) freezes every tab outside
the few most recently used, on recency rank rather than a clock. Frozen tabs then become
eligible for `kDiscardFrozenBrowsingInstancesWithGrowingPMF`, which is **enabled by
default** and discards a frozen tab whose private footprint grows past 100 MB.

That chain took Chrome from **16.7 GiB to 1.5 GiB** with all 138 tabs still in the strip:
14 live renderers against 138 URLs in the session file, the rest discarded and reloading on
click. System availability went 21% → 56%.

It is opportunistic rather than a policy — it catches tabs that *grow* after freezing, so it
cannot be relied on to hit a target. But it is the only thing that produced a large
reclaim, and it did so unattended.

## Freeze exemptions, read out of the binary

A tab is never frozen while it is: `Audible`, `RecentlyAudible`, `Visible`,
`NotificationPermission`, `PictureInPicture`, `WebRTC`, `Loading`, `DevToolsOpen`,
`CapturingVideo`/`Audio`, `CapturingWindow`/`Display`, `BeingMirrored`, `HoldingWebLock`,
`HoldingBlockingIndexedDBLock`, `ConnectedToBluetoothDevice`, `ConnectedToHidDevice`,
`ConnectedToSerialPort`, `OptedOut`.

`NotificationPermission` is the useful one: any site granted notifications is exempt
outright. `ConnectedToHidDevice` covers the WebHID configurators that decided
`2026-08-23_chrome-only.md`. Tunables: `num_protected_tabs` (default 5),
`unfreeze_interval` (1 minute), `unfreeze_duration` (5 seconds).

## What was committed (historical, 2026-08-23)

| Commit | What | Delivers |
|---|---|---|
| `97a3abd` | `HighEfficiencyModeEnabled`, `MemorySaverModeSavings: 2` | the 2h idle discard, the floor |
| `858f682` | `--enable-features=InfiniteTabsFreezing` | the freeze, and the discard chain that follows it |
| `a268cd5` | `base/low-memory-monitor/` + `LinuxLowMemoryMonitor` | on-demand cache purge only |
| `f5ded87` | `RestartPreventExitStatus=1` | stops the daemon retrying a deliberate refusal |
| `c580df9` | `writers.writePython3Bin` | build-time flake8 on the daemon |
| `3a0d05f` | removed `RestoreOnStartup` | it never took effect; see *Open* |

_Amended 2026-09-04: the three Chrome rows no longer describe `brave.nix`. The Memory Saver
policies were dropped (mandatory-only, so the setting is a click), `InfiniteTabsFreezing`
was measured inert and removed, and `RestoreOnStartup = 5` is declared again at the
recommended level, where it works. The `low-memory-monitor` rows still hold. See
`2026-08-25_brave-settings.md` and `2026-08-25_brave-memory-measured.md`._

`6f3b75c` added that `RestoreOnStartup` policy and `3a0d05f` removed it. It never worked:
Chrome started fresh well after the policy was live, read it, and still opened to the New
Tab page. The managed-policy channel itself is fine — the Bitwarden forcelist in the same
directory installs its extension — so the failure is specific to that policy and was never
diagnosed.

## Two switches that share one command line

`programs.google-chrome.commandLineArgs` carries both features in a single
`--enable-features`. This is deliberate and fragile: the nixpkgs wrapper emits its own
`--enable-features=WaylandWindowDecorations` when `NIXOS_OZONE_WL` and `WAYLAND_DISPLAY`
are both set, and **Chrome keeps switches in a map rather than merging them**, so the last
one on the line wins outright. `NIXOS_OZONE_WL` is unset here and that branch does not
fire. If it is ever turned on, the two feature lists must be merged into one switch or the
Wayland features disappear silently.

## The plan that was not built

`chrome.tabs.discard()` is a public, stable extension API, and an extension can apply
whatever policy it likes rather than waiting on Chrome's internals. Confirmed present in
the 151 binary along with `chrome.system.memory.getInfo()` (`availableCapacity`) and
`chrome.tabs.query()` returning `lastAccessed`, `audible`, `autoDiscardable`.

Two extensions, kept separate because they are different jobs with different permissions:

- **tab-reaper** — poll available memory on our own thresholds, discard
  least-recently-accessed tabs until back under, skipping active, audible and pinned. This
  is the reaping Chrome will not do, using the button Chrome hands to extensions.
- **tab-snapshot** — record the tab set and restore it. Wanted independently of memory: see
  *Open*.

**Deployment is the open decision.** `--pack-extension` is absent from the build, so Chrome
will not sign a CRX. Either `--load-extension` from a store path — fully declarative, no
secrets, but it needs a `key` in the manifest to pin the extension ID or `chrome.storage`
data is lost on every rebuild, and it raises a developer-mode warning — or a signed CRX
installed through `ExtensionSettings` with a `file://` update URL, which is quieter but
means owning a signing key. `programs.google-chrome.nativeMessagingHosts` already exists in
the HM options and is the clean route for writing snapshots to a path outside the profile.

## Verification

- Daemon owns the bus name as its own system user under systemd, `Type=dbus`, and an
  ordinary user session receives its broadcasts — tested with a standalone listener, which
  is exactly Chrome's position.
- Reader functions checked against live kernel values: reported 21.4% where
  `/proc/meminfo` gave 6822536/31883480.
- Chrome demonstrably reacts to the signal (the 7.8% → 22.7% purge above).
- Chrome demonstrably does **not** discard on it (255 sustained, four minutes, zero
  discards).
- `chrome://discards` showed a large majority frozen, confirming the freeze flag applies.

## Open

- **No session restore, and no snapshot.** This is the sharpest open item. `RestoreOnStartup`
  did not work and was removed, so a Chrome restart or an earlyoom kill drops every tab.
  This bit once on 2026-08-23: ~148 tabs were lost to a restart and recovered only because
  the session file had been copied out before Chrome deleted it. earlyoom's `--prefer`
  regex names `chrome`, `chromium`, `brave` and the build tools (`base/earlyoom.nix`),
  which makes the browser the first thing killed under pressure. Until
  **tab-snapshot** exists, nothing protects the tab set.
- **Chrome is four patch releases behind.** 151.0.7922.75 here against 151.0.7922.173
  upstream and in nixpkgs master; the flake's nixpkgs is pinned 2026-08-05. Same major, so
  no extension API differs, but Chrome patch releases are near-always security fixes.
- **Brave is being evaluated** as of 2026-08-23. It is Chromium, so every finding above
  about Linux memory management applies unchanged, and Chrome extensions load in it. What
  differs is Brave's own additions, which is what the evaluation is for.
- The `RestoreOnStartup` failure was never explained. `chrome://policy` would have said
  whether it read as OK or Ignored, and was never checked.
- Nothing here was tested past one evening. The 2-hour idle timer has never been observed
  firing, because every measurement window was interrupted by a restart that reset it.
