# 2026-08-21_memory-pressure-and-swap-tiers.md: what this box does when RAM runs out

_Snapshot: 2026-08-21. Status: **LANDED** (as of 2026-09-04; was PARTLY LANDED, TWO PIECES
WAITING ON A RESTART — one piece retired 2026-08-23, the other landed at a reboot; see the
amendments below). Three commits: `cfb3bfb` added the disk swap tier and is live, `9b4d5ab`
raised zram and dropped swap readahead, `41f93bc` turned on Firefox tab unloading. All three
are committed and all three are applied to the running system's config, but the last two
have **not taken effect yet**: zram cannot resize while loaded, so it waits on a reboot, and
Firefox has been running since 2026-08-19 so it is still reading the old policy file. Subject:
`modules/features/base/{zram,swapfile,earlyoom}.nix`, `modules/features/monitoring/ram-alert.nix`,
`modules/features/browsers/firefox.nix`._

_Amended 2026-08-23: **Firefox was removed** (`subsystems/browsers/2026-08-23_chrome-only.md`),
which retires the tab-unloading item entirely rather than completing it — `41f93bc` is now
dead code in history and the pref never took effect on this machine. The zram half is
untouched and still waits on a reboot. Chrome's Memory Saver is a different mechanism and is
NOT a measured substitute; the 4.64 GB the browser held in the census below is now Chrome's
number to re-measure, not Firefox's._

_Amended 2026-09-04: **the zram half landed.** The reboot came: zram is 45.6G live (150 % of
RAM), `vm.swappiness` 180 and `vm.page-cluster` 0 are in effect together, so the "worse
state" below is history. Three other things moved since the snapshot. **A rung was added to
the ladder** (2026-08-25): `modules/features/base/low-memory-monitor/` publishes the D-Bus
`LinuxLowMemoryMonitor` interface at 25 / 15 / 8 % MemAvailable and Brave subscribes to it,
so the browser sheds memory before ram-alert warns the human at 10 % and earlyoom kills at
4 % — measured 2026-08-25 as a 5 GiB shed with no tab lost. The ladder is now
low-memory-monitor / ram-alert / zram / swapfile / earlyoom. **The browser is Brave** since
2026-08-25, and its number was measured rather than left as Chrome's to re-measure:
`subsystems/browsers/2026-08-25_brave-memory-measured.md`. **Root is LUKS2+btrfs**
(`cryptroot` on nvme0n1p2) since the 2026-09-03 reinstall; the swapfile's `randomEncryption`
stays on as redundant by decision (`base/swapfile.nix`), so the hibernation landmine stands.
**restic is off** since 2026-09-02 (`my.services.restic.enable = false` in the host), which
moots step 2 below while it stays off._

## The machine, because the numbers only mean something against it

| | |
| --- | --- |
| CPU | AMD Ryzen 7 9800X3D, 16 threads |
| GPU | RTX 5080, 16 GB VRAM |
| RAM | 32 GB installed, **30.4 GiB usable** (`MemTotal` 31881424 kB) |
| Board | MSI PRO B850-P WIFI (MS-7E56), AM5, four DDR5 slots |
| Root | ext4 on `/dev/nvme1n1p2`, 915 GB, **not** encrypted (_2026-08-21; LUKS2+btrfs `cryptroot` on nvme0n1p2 since the 2026-09-03 reinstall_) |

The CPU and GPU matter because they rule out the obvious reading. Nothing here was ever
slow. Every symptom on this page is memory capacity, and capacity failures on Linux read
as freezes and killed processes, which is easy to mistake for a performance problem.

## What was actually wrong

zram was the **only** swap. `swapDevices` was `[ ]` and had always been. So the machine
had exactly one place to put a page it could not keep, and when that filled there was no
next tier: allocation failed outright and earlyoom started killing. There is no gradual
degradation in that arrangement, which is why it felt like hitting a wall rather than
slowing down.

Caught in the act, from `journalctl -u earlyoom`:

```
mem avail: 839 of 22717 MiB (3.69%), swap free: 0 of 15566 MiB (0.00%)
low memory! at or below SIGTERM limits: mem 4.00%, swap 10.00%
sending SIGTERM to process ... "nix" ...
```

`swap free: 0` is the whole story. Note also that the kernel's own accounting was not
under stress at that moment: `/proc/pressure/memory` read `full avg10=0.10`, and there
had been no kernel OOM kills in 24 hours. Memory management was working. It had simply
run out of room to work with.

### Where the memory actually goes

Measured with **PSS**, not RSS, so shared libraries are not counted once per process.
This is the number to trust; the RSS view of the same moment overstated the total by
roughly 7 GB and made the game look like the only problem.

| what | PSS | procs |
| --- | --- | --- |
| Claude Code | 5.67 GB | 20 |
| Firefox | 4.64 GB | 25 |
| voxtype | 2.43 GB | 1 |
| ghostty | 1.41 GB | 20 |
| niri + quickshell | 1.11 GB | 5 |
| Thunderbird | 0.64 GB | 1 |
| Steam | 0.49 GB | 11 |
| TradingView | 0.44 GB | 14 |
| Discord | 0.37 GB | 8 |
| **total userspace** | **18.22 GB** | |

Two things fall out of this table. The largest single consumer is 20 concurrent Claude
Code sessions in 20 ghostty windows, together **7.08 GB**, more than the running game was
using. And voxtype holds 2.43 GB in one process because it keeps Parakeet TDT 0.6B
resident in fp32 (0.6B parameters at 4 bytes is exactly that); quantized it would be
roughly 600 MB for the same behaviour.

`Committed_AS` was 113 GB against a `CommitLimit` of 31.8 GB. That is ordinary overcommit,
not a fault, and it is not evidence of anything. It is recorded here only so nobody
rediscovers it and treats it as the smoking gun.

## What landed

**`cfb3bfb` — the disk tier.** `modules/features/base/swapfile.nix`, a new file:

- `/var/swapfile`, 32 GiB, created once by the generated `mkswap-var-swapfile.service`
  (it compares the file's real size against the configured size, so the `dd` is a
  first-boot cost, not a per-boot one).
- **`priority = 1`, against zram's `5`. Higher priority wins**, so zram keeps taking the
  hot pages and the disk file only receives what zram could not hold. Inverting these two
  numbers would send pages to the SSD while compressed RAM sat empty, which is the exact
  failure the file exists to prevent. `zramSwap.priority` is now pinned in `zram.nix`
  rather than inherited, so an upstream default change cannot silently flip the order.
- **`randomEncryption.enable = true`.** Root is plain ext4, so without it every swapped
  page is process memory in cleartext on disk, readable from any later boot. zram never
  had that exposure because it never left RAM; adding a disk tier is what created it.
  _Amended 2026-09-04: root is LUKS2 since 2026-09-03; this stays on as redundant by
  decision (`base/swapfile.nix`)._
- `vm.swappiness = 180`. The default of 60 is tuned to avoid slow disk swap. With zram as
  the first tier, holding back from swapping only evicts page cache instead.

Verified live:

```
NAME       TYPE       SIZE  USED PRIO
/dev/zram0 partition 15.2G 12.7G    5
/dev/dm-1  partition   32G    0B    1
```

`dm-1` rather than `/var/swapfile` is the proof encryption is active: the swap device is
the dm-crypt mapping, not the file.

**`vm.page-cluster = 0`** (in `zram.nix`, applied live). The default of 3 means 8 pages
faulted per swap-in, which is readahead for rotational disks where the seek dominated.
zram has no seek, so seven of those eight are needless decompressions.

## What is staged and what it is waiting on

| change | commit | where | waiting on |
| --- | --- | --- | --- |
| zram 50% → 150% | `9b4d5ab` | `base/zram.nix` | **a reboot** |
| ~~Firefox tab unloading~~ | `41f93bc` | ~~`browsers/firefox.nix`~~ | **RETIRED 2026-08-23** |

The zram change is already written into the running system: `/etc/systemd/zram-generator.conf`
reads `zram-size=150 / 100 * ram`. It has not taken effect, for the reason in the table.

The tab-unloading change never did take effect. It was waiting on a Firefox restart that
never came, and the browser was removed on 2026-08-23 with the pref still unapplied. The
analysis below is kept because the finding — that the same tab count behaves better on macOS
because of a per-platform default, not because of the hardware — is the durable part.

Until the reboot the machine is in the **worse** of the two states, not the better one:
`vm.swappiness=180` is live against a zram that is still 15.2 GB and still fills. See the
second incident below. _Amended 2026-09-04: the reboot came; zram reads 45.6G with
swappiness 180 and page-cluster 0._

**zram at 150%** is the largest lever on this page. Measured compression on this working
set is 3.4-3.8x, so 150% of 30.4 GB is roughly 45.6 GB of pages held in about 12 GB of
real RAM, which close to doubles what the box holds before anything reaches the disk. It
is also the one setting here that can make things *worse* if the ratio does not hold:
video buffers, encrypted blobs and game textures compress near 1x, and at 1x this setting
would try to spend 45.6 GB of a 30.4 GB machine. Check the live ratio with
`awk '{print $1/$2}' /sys/block/zram0/mm_stat` and walk it back toward 100 before looking
anywhere else.

**Firefox tab unloading** (retired unapplied, see above) is why the same tab count behaved
better on macOS.
`browser.tabs.unloadOnLowMemory` ships **true on Windows and macOS and false on Linux**
(checked against 153.0.3: the preprocessed `greprefs` for this build carry `false`). It
does work here; the Linux path drives unloading off PSI, reading the same
`/proc/pressure/memory` this kernel already exposes
(`nsIAvailableMemoryWatcherTestingLinux`, `setPSIPathForTesting` in `libxul`). Cost: a
dropped tab reloads on click, and a few web apps reset rather than restoring state.
`browser.tabs.min_inactive_duration_before_unload` is left at its 10-minute default.

## Two incidents, both instructive

**A verification build cost a running game.** A `nix build` was started while the machine
sat at 839 MiB available with swap already at zero. earlyoom killed the build twice, then
`nix-daemon`, then Wardogs (8.7 GB). This is working as configured, not a bug:
`earlyoom.nix` lists `nix` in `--prefer`, so builds are chosen first under pressure. The
lesson is operational. **Do not rebuild this machine while it is under memory pressure.**
Check `free -h` first.

**swappiness landed without its other half, and the machine thrashed.** `vm.swappiness=180`
applies instantly; the zram resize needs a reboot. For a period both were true at once, so
the kernel was evicting aggressively into a zram that was already 100% full, which meant
every evicted page went to the SSD. `vmstat` during it:

```
r  b     free     si     so     bi     bo  us sy id wa
23 72  410044 207800 282744 359088 416608  29 25  0 46
11 93  487696 100428 224996 211992 371808  25 19  0 56
```

46-56% I/O wait, **zero idle**, and 200-280 MB/s moving in *both* directions at once.
Load average hit 45 on 16 threads, almost all of it processes blocked on disk. It settled
without intervention once the workload eased.

The general rule this produces: **a swappiness tuned for zram assumes zram has room.**
The two settings are one change and must land together, which here means a single reboot.
Two restic backups running concurrently on the same NVMe (one of them 2 days 10 hours old)
made the disk contention materially worse.

## Proposed next steps

Ordered by value. None of these are implemented.

**1. Protect the desktop from reclaim.** cgroup v2 is active, and the session layout makes
this clean:

```
niri.service            <- session.slice     (the compositor)
noctalia-shell.service  <- app.slice         (the bar)
app-niri-ghostty-*.scope <- app.slice        (the 20 terminals and Claude sessions)
restic-backups-*.service <- system.slice
```

`MemoryLow=` on `niri.service` and `noctalia-shell.service` marks their pages as reclaimed
last. They are about 1.1 GB together, so this reserves almost nothing and makes it
impossible for the compositor and bar to be paged out. When a Linux desktop "freezes"
under memory pressure, this is usually what happened: the code that draws the cursor went
to disk. Highest value per unit of risk on this list.

**2. Make restic yield.** It currently runs with `Nice=0`, `IOSchedulingClass=2` and no
memory limit, competing on equal terms with the desktop for the NVMe that now also holds
swap. `IOSchedulingClass=idle` plus a `MemoryHigh=` cap. Also worth establishing whether
the 2-day run is progressing or stuck. _Amended 2026-09-04: restic is off since 2026-09-02
(`my.services.restic.enable = false` in the host); this step waits on restic coming back._

**3. `vm.watermark_scale_factor`, currently 10 (the default).** This sets how early
background reclaim starts. Too low and the kernel waits until memory is nearly gone and
then does *direct reclaim*, stopping an application mid-work to free memory itself. Direct
reclaim is what a freeze physically is. Raising it to 100-200 starts `kswapd` sooner at
the cost of a few hundred MB held in reserve.

### Considered and rejected

- **A bigger swapfile.** It peaked at 12.8 GB of 32 GB during the worst thrash on record.
  Capacity was never the constraint, traffic was. More disk swap changes nothing, and
  anything actually living there is 50-100x slower than RAM.
- **`MemoryHigh=` on `app.slice`** to push the terminals and Claude sessions out first. It
  would work, but crossing `MemoryHigh` throttles the group, so this deliberately slows
  the thing being actively used in order to protect everything else. Closing a few
  sessions achieves the same for free.
- **More RAM.** The board takes it and 2x32 GB or 2x48 GB in A2/B2 would end the problem
  outright. Rejected by preference in favour of optimization. Recorded because it remains
  true, and because filling all four DIMM slots on AM5 forces a memory clock drop that
  costs real frame rate on a 9800X3D, so the upgrade path is *replacing* the pair, never
  adding to it.
- **Lowering `dom.ipc.processCount`** (default 8, `webIsolated` 4). A real memory saving,
  but Fission's per-site processes are a security boundary, and weakening site isolation
  is the wrong currency to pay in. Tab unloading gets most of the benefit at no such cost.

### Not scheduled

Quantizing voxtype's model to int8 would return roughly 1.8 GB from a daemon that is idle
almost all the time. Independent of everything above.

## Landmines

- **zram cannot be resized while loaded.** Changing `memoryPercent` writes the generator
  config immediately but does nothing until the device is recreated. Do not force it with
  a live `swapoff` on a full 15 GB zram: that pulls every stored page back into RAM
  *decompressed*, on a machine that by definition has no room for them. Reboot.
- **`vm.swappiness` and zram sizing are one change.** See the second incident above.
- **`randomEncryption` rules out hibernation**, permanently, for as long as it is on. The
  resume image would be written under a key that no longer exists when it is read back.
  If root ever gets LUKS (`backlog/2026-08-19_staged-rollout.md`), revisit which layer
  should own this. _Amended 2026-09-04: root got LUKS 2026-09-03 and the question is
  decided: `randomEncryption` stays on as redundant (`base/swapfile.nix`), so hibernation
  stays out._
- **gitleaks blocks the full cipher string.** Spelling `aes-xts-plain64` in a comment
  scores as a high-entropy `generic-api-key` and fails the pre-commit hook. `zram.nix`
  and `swapfile.nix` say "AES-XTS" for this reason and say so inline.
- **earlyoom kills `nix` first**, by configuration. Builds are the first casualty of
  memory pressure on this machine, which is exactly when you are most likely to be
  rebuilding to fix it.
- **Swap priority is highest-wins.** `zramSwap.priority = 5` must stay above
  `swapDevices.*.priority = 1`. Both are pinned explicitly rather than inherited.
