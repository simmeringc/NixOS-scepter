# 2026-08-22_monitoring-stack.md: what watches this machine, and what it misses

_Snapshot: 2026-08-22. Status: **SURVEYED AND MEASURED, TWO DEFECTS OPEN.** Eight modules
in `modules/features/monitoring/`, every one installed and running. Every claim below was
taken from this hardware today with `strace`, `/proc`, and the binaries themselves, not
from documentation. Two defects are open and neither is fixed here: btop's GPU support is
compiled in and dead on this box, and energy is unreadable by any tool. TMOG, packaged
today, cost about 200x btop to run and exited on its own twice without explanation;
**removed 2026-08-23**, kept below as a documented option. Subject:
`monitoring/btop.nix`, `nvtop.nix`, `lm-sensors.nix`, `bandwhich.nix`, `gdu.nix`,
`filelight.nix`, `fastfetch.nix`, `ram-alert.nix`._

## What this subsystem owns, and what it does not

Monitoring owns **observation**: the tools that tell a human what this machine is doing
right now, and the one alert that interrupts them when it matters. It does not own the
machine's *reactions*. Three neighbours own those, and the split is deliberate:

| Concern | Owner | Why not here |
|---|---|---|
| Reacting to memory exhaustion (earlyoom kill, zram, swap tiers) | `memory-management/` | acting on a reading, not taking one |
| Disk health: smartd, self-tests, the collector timer, the app | `storage/` | SMART is a property of the storage, and disk-manager already owns the surface |
| In-game FPS and frametime overlay (MangoHud) | `gaming/` | a Vulkan layer inside one process, not a system view |

`ram-alert.nix` sits on the seam and stays here: it only reads `/proc/meminfo` and posts a
notification. The kill decision belongs to earlyoom, one tier down, at 4% where this warns
at 10%; between them, since 2026-08-25, `base/low-memory-monitor/` tells the browser to shed
at 15% over D-Bus — a reaction, so it belongs to `memory-management/`, not here.

## The roster

All eight modules are Home Manager, all gated on a role, none carry a host option. Versions
are what is installed today.

| Module | Tool | Role gate | The question it answers |
|---|---|---|---|
| `btop.nix` | btop 1.4.7 | cli | everything at once, the default dashboard |
| TMOG (removed 2026-08-23) | was 0.1.1 | graphical | the same, readable, at a large cost; option note below |
| `nvtop.nix` | nvtop 3.3.2 | cli | which process is using the GPU |
| `bandwhich.nix` | bandwhich 0.23.1 | cli | which process is using the network, and to where |
| `lm-sensors.nix` | lm_sensors 3.6.2 | cli | raw temperatures, fans, voltages; also btop's backend |
| `gdu.nix` | gdu 5.36.1 | cli | what is eating the disk, at a prompt |
| `filelight.nix` | filelight 26.04.3 | graphical | the same, as a sunburst you can click |
| `fastfetch.nix` | fastfetch 2.66.0 | cli | what the machine *is*, not what it is doing |
| `ram-alert.nix` | local script | graphical | interrupt me before earlyoom chooses for me |

`btop.nix` and `fastfetch.nix` use `programs.*` Home Manager modules; the rest are bare
packages because no `programs.*` module exists.

**TMOG is removed (2026-08-23) and stays available as an option.** Removed one day after
packaging, on three grounds measured below: 67% of a core sustained while idle, half a
gigabyte resident with 151 MB swapped, and two unexplained exits — for a proprietary
freemium app whose best pages are paywalled. The working module (appimageTools.wrapType2
over the vendor AppImage, hash-pinned, launcher entry and icons lifted out) is one file:
restore it from git history (`57d0e1a` added it, `013b12f` corrected its update-pin
comment), rebuild, and it is back in the launcher. Its silent-pin caveat travels with the
file. Everything measured about it in this document remains true of 0.1.1.

## Coverage by axis

Read down the axis, not across the tool. Nothing owns two axes well.

| Axis | Live view | Per-process | Depth |
|---|---|---|---|
| CPU, per core | btop, TMOG | btop, TMOG | complete |
| Memory | btop, TMOG | btop, TMOG | TMOG also reads `/proc/pressure/memory` (PSI); btop does not |
| Disk throughput | btop, TMOG | **TMOG only** | btop never reads `/proc/<pid>/io` |
| Disk capacity | gdu, filelight | n/a | TMOG's page is paywalled |
| Disk health | *storage subsystem* | n/a | outside this subsystem |
| Network throughput | btop, TMOG | bandwhich | TMOG's per-connection page is paywalled |
| GPU, device level | nvtop, TMOG | — | **btop's is dead here, see below** |
| GPU, per process | **nvtop only** | nvtop | TMOG cannot, structurally |
| Temperatures | btop, TMOG, sensors | n/a | all three read `/sys/class/hwmon` |
| Energy / power draw | none working | n/a | blocked by permissions, see below |
| Inventory | fastfetch | n/a | one shot, not live |
| Open file handles | **TMOG only** | TMOG | reads `/proc/<pid>/fd` each round |

## What was measured

Both dashboards were traced with `strace -f -e trace=openat` while running normally on this
box (AMD Ryzen 7 9800X3D, 16 logical CPUs, RTX 5080, ~600 processes).

Per-process files read, per sampling round:

| File | TMOG | btop |
|---|---|---|
| `/proc/<pid>/stat` | every round, twice | every round |
| `/proc/<pid>/status` | every round | once, then cached |
| `/proc/<pid>/io` | every round | never |
| `/proc/<pid>/fd` | every round | never |
| `/proc/<pid>/cgroup` | every round | never |
| `/proc/<pid>/cmdline`, `/comm` | never | once, then cached |
| sample rate | ~2.2 Hz | 0.5 Hz (`update_ms = 2000`) |
| per-core frequency | all 16 cores | `policy0` only |

So TMOG collects strictly more per process, at four times the rate, and caches nothing.
btop reads exactly one thing TMOG does not: `/proc/spl/kstat/zfs/arcstats`.

Cost, measured steady-state within the same minute, after startup settled:

```
TMOG   50.3% of one core   508 MB RSS   72 threads
btop    0.25% of one core     8 MB RSS
```

That is roughly 200x the CPU and 60x the memory. Part is Qt compositing animated graphs
rather than collection, and part is the 4x sample rate with no caching, but the ratio is
the ratio.

The spot measurement holds over a long run. systemd's own accounting for an 18-minute
session, idle on the Summary page the whole time:

```
tmog.service: Consumed 12min 8.488s CPU time over 18min 4.700s wall clock time,
              288.4M memory peak, 151.2M memory swap peak.
```

12m8s of CPU in 18m5s of wall clock is 67% of one core, sustained, doing nothing but
drawing its own summary. It also swapped 151 MB.

## Defect 1: btop's GPU support is dead on this box

`btop --version` reports `Configured with: cmake -DBTOP_STATIC=FALSE -DBTOP_GPU=ON`, so the
support is compiled in. It still shows nothing, for two independent reasons.

First, the library is never found. btop `dlopen`s `libnvidia-ml.so.1` and every attempt in
the trace returns `ENOENT`:

```
openat(..., "…-glibc-2.42-67/lib/libnvidia-ml.so", O_RDONLY|O_CLOEXEC) = -1 ENOENT
openat(..., "…-gcc-15.3.0-lib/lib/libnvidia-ml.so", O_RDONLY|O_CLOEXEC) = -1 ENOENT
openat(..., "…-xgcc-15.3.0-libgcc/lib/libnvidia-ml.so", O_RDONLY|O_CLOEXEC) = -1 ENOENT
```

It searches its own RUNPATH and never looks in `/run/opengl-driver/lib`, which is where the
library actually is on NixOS:

```
/run/opengl-driver/lib/libnvidia-ml.so.1 -> …-nvidia-x11-595.84/lib/libnvidia-ml.so.1
```

nvtop works because its RUNPATH contains `/run/opengl-driver/lib` outright, and it correctly
enumerates both devices (`AMD Ryzen 7 9800X3D`, `NVIDIA GeForce RTX 5080`). TMOG works
because the FHS sandbox `appimageTools` builds around it exposes the driver path: it reaches
`/dev/nvidiactl`, `/dev/nvidia0`, and `/proc/driver/nvidia/params` in the trace. The
AppImage sandbox accidentally solves what the native package does not.

Second, even with the library found, `~/.config/btop/btop.conf` has
`shown_boxes = "cpu mem net proc"` with no `gpu0`, so there is no box to draw into.

The fix is two parts and neither is applied yet: give btop's wrapper
`/run/opengl-driver/lib` on its library path (`addDriverRunpath`, or an
`LD_LIBRARY_PATH` wrapper), and add `gpu0` to `shown_boxes` through the
`programs.btop.settings` attrset, which `btop.nix` does not currently set at all.

**Until then, `btop.nix`'s own header comment overstates it.** It claims btop covers "CPU,
memory, disks, network, processes, and GPU". The GPU half is false on this machine.

## Defect 2: energy is unreadable by anyone

TMOG tries `/sys/class/powercap` 303 times in a 27-second trace and displays `—`. The
reason is permissions, not code:

```
.r-------- root  /sys/class/powercap/intel-rapl:0/energy_uj
```

RAPL counters have been root-only since the power side-channel disclosures, and relaxing
that mode is a real trade rather than a config tweak. No tool in this subsystem reads
energy today, and none will without that decision being made deliberately. Recorded here so
the empty panel is not re-investigated.

## TMOG: what it actually is

Packaged today from upstream's AppImage. Three things are worth stating because none are
visible from the UI.

**It is not FOSS.** No source is published, no license file ships in the package, and there
is no EULA. The only public repo is `PlummersSoftwareLLC/tmog-feedback`, an issue tracker
with no code, no releases, and no license. The `PRO` divider in the sidebar is a paywall,
per strings in the binary:

```
A TMOG Pro license is required to inspect installed applications.
A TMOG Pro license is required to run benchmarks.
A TMOG Pro license is required to scan disk space.
Upgrade to inspect live sockets, endpoints, exposure, and owning processes.
Upgrade to unlock live power, temperature, utilization, and clock sensor statistics.
```

Five pages are locked: Power & Freq, Connections, Installed Apps, Disk Space, Benchmarks.
Summary, Processes, Performance, System Info, Startup apps, Users, and Services are free.
Notably it already reads `/proc/net/tcp` and `/proc/<pid>/fd`, which is exactly the
socket-to-process mapping the locked Connections page needs. The collection is there; the
display is sold.

**It cannot do per-process GPU.** This is not a permissions problem. The complete NVML
symbol set in the binary is `GetClockInfo`, `GetCount_v2`, `GetDecoderUtilization`,
`GetEncoderUtilization`, `GetEnforcedPowerLimit`, `GetHandleByIndex_v2`, `GetMaxClockInfo`,
`GetMemoryInfo`, `GetName`, `GetPowerUsage`, `GetTemperature`, `GetUtilizationRates`,
`GetUUID`. There is no `GetComputeRunningProcesses`, `GetGraphicsRunningProcesses`, or
`GetProcessUtilization`. The code never asks which process is using the GPU, so nvtop keeps
that axis permanently.

**The version pin will never tell you it is stale.** Upstream overwrites the same
`/downloads` path on every release, so the hash is the only version marker. Nix only
re-downloads when the fetch output is missing from the store, and the extracted copy stays
in the system closure, so the fetch never re-runs and never notices upstream moved. The
binary carries no update checker either. The result is silent indefinite pinning to 0.1.1.
The only signal is the HTTP header, which read `Sat, 22 Aug 2026 18:47:53 GMT` when this was
packaged:

```sh
curl -sI https://tmog.org/downloads/TMOG-Task-Manager-Linux-x86_64.AppImage | grep -i last-modified
```

**It exits on its own, and nothing says why.** Twice in one afternoon, from an idle window
on the Summary page. The second time was an 18-minute transient unit that ended with no
error line, no signal, and no core dump (`coredumpctl` is empty); systemd recorded the run
as normal and the last thing the app logged, four and a half minutes before it went, was
its own integrity guard firing:

```
tmog: snapshot dropped (snapshot failed the coherence check); 1 so far
```

A second instance had been launched during the first occurrence, which would explain that
one as single-instance handoff. Nothing explains the second. Treat it as an application you
open rather than one you leave running, until it survives a long unattended session.

Nothing in the Processes or Performance pages was driven, because that means clicking around
a live desktop.

## Gaps

Named so they are not rediscovered as surprises.

1. **No history and no retention, for METRICS.** Every tool here is instantaneous. Nothing
   answers "was the GPU pinned at 3am" or "is memory worse than last week". `btop.nix`'s
   comment already flags `services.netdata` as the shape of that answer; it is a
   NixOS-class service and would be a new module, not a change to an existing one.

   Narrowed 2026-08-25: this gap used to be stated for observability generally, and the
   EVENT half of it is now closed. Every program that runs is recorded and archived
   indefinitely (`subsystems/security/logging/2026-08-25_log-retention-plan.md`), so "what
   ran at 3am, on any past date" is answerable with `security-manager logs`. What is still
   missing is the continuous numeric series — CPU, memory, temperature over time — which is
   a different kind of data and the only thing netdata would add here.
2. **No alerting except memory.** `ram-alert.nix` is the only thing that interrupts a human
   (low-memory-monitor acts at 15%, but it tells the browser, not the person). Disk
   fill, thermal events, and a GPU pinned at 100% all pass unremarked. Disk health is the
   exception and it is covered next door by disk-manager's smartd.
3. **Per-connection network needs a second tool.** bandwhich covers it, but only as a TUI
   you run deliberately; TMOG's equivalent page is paywalled.
4. **Nothing watches the monitors.** TMOG at half a core is the largest single consumer in
   this subsystem, and only a human noticing would catch it.

## Open items

None are actioned by this document.

1. Fix btop's NVML path and add `gpu0` to `shown_boxes`, then correct `btop.nix`'s header
   comment. Until fixed, the comment is the misleading part, not the code.
2. Decide whether TMOG stays. It is the most readable surface here and gathers the most, and
   it is proprietary, partly paywalled, and costs 200x btop. Keeping btop as the always-on
   tool and TMOG as the one you open deliberately is the current working answer.
3. Decide whether history is wanted at all, before reaching for netdata.
