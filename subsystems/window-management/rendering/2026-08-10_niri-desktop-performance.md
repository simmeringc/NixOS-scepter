# 2026-08-10_niri-desktop-performance.md: workspace switching latency and idle CPU

_Snapshot: 2026-08-10. Status: one fix LANDED (`365ad16`, the post-switch settle cut
from 400ms to 150ms). Two items CLOSED by decision, not by code: the wheel cooldown
stays at 150ms, and the serial action chain keeps its ordering guarantee. Two items
OPEN and deferred: the shell's idle CPU (unknown cause, needs diagnosis) and the Qt
startup paid on every workspace keypress. Everything below was measured on this machine,
DP-3 at 3840x2160 physical / 2560x1440 logical, scale 1.5, 60Hz. Subject of the pass:
`modules/features/desktop/niri/niri-desktops/` and the workspace keybinds in
`modules/features/desktop/niri/config.kdl`._

## Where a workspace switch goes

Traced with `niri msg event-stream` timestamped at nanosecond resolution. The batch in
this trace was three commands; larger batches add ~4ms each.

| stage | cost |
| --- | --- |
| `noctalia-shell ipc call` (the keybind's spawn) | 22-27ms |
| plugin: `readModel`, build the batch, start the `Process` | ~30ms |
| `sh -c` chain, ~4ms per `niri msg` spawn | 12-20ms |
| niri applies the batch and animates | ~100ms |
| **keypress to visually settled** | **~180ms** |
| settle window before the *next* switch may start | was 400ms, now 150ms |

The settle gates the next switch, not just the reconciler, so it was paid per step while
cycling rather than once. Four back-to-back switches used to land at +0 / +527 / +961ms.
They now land at +0 / +536 / +686ms, taking the gap between drained switches from 434ms
to 137ms. Verified over 12 rapid alternating switches: window count unchanged, every
window still reachable, nothing stranded on either output.

## Idle CPU

Sampled from `/proc/<pid>/stat` (utime+stime), 8 consecutive 2s windows with no input.

| process | terminals visible | same terminals parked |
| --- | --- | --- |
| niri | 100-150% of one core | 20% |
| noctalia-shell | ~50%, bursting to 150% | ~50% |

Two readings fall out of this:

- **niri's load is the workload, not the plugin.** It is compositing 4K at 60Hz with
  terminals whose status lines repaint continuously. Parking drops it to 20%, so the
  isolation is doing its job.
- **The shell's ~50% is flat regardless of what is on screen.** That is the real
  smoothness tax: a 60Hz frame budget is 16.7ms shared by compositor, shell and apps,
  and a permanent half-core of load removes the headroom that absorbs a switch or an
  animation. Nothing here is slow; there is simply no slack when something extra lands.

## Open, ranked

### 1. Shell idle CPU (biggest win, cause unknown)

This is a diagnosis, not a fix. It is the only item that affects every animation, scroll
and drag rather than one action. It is also the cheapest thing on the list to *learn*,
and what it finds decides whether item 2 is worth building at all.

Already ruled out: the niri-desktops plugin. Every timer in it is one-shot, nothing
repeats, and the CPU is identical whether workspaces are visible or parked. So it is
Noctalia itself or one of the other four plugins (airlock, backup-status,
keybind-cheatsheet, privacy-indicator). _Amended 2026-09-04: the plugin set is now
keybind-cheatsheet, sc-niri-desktops, sc-privacy-dot and sc-system-settings; the airlock
and backup-status pills were retired 2026-08-29 with the System Settings consolidation._

Start narrow, before touching any plugin. A clean per-thread sample at true idle
(`/proc/<pid>/task/*/stat`) halves the search space in about two minutes:

- **render thread hot** means something repaints continuously, so an animation is
  running somewhere. Usually one widget.
- **main thread hot** means something polls. Usually one timer, so one plugin.

An earlier per-thread sample caught `QQuickPixmapReader` plus four pooled threads at
high load, which is image decoding (the wallpaper), but it overlapped a workspace switch
and says nothing about the baseline. Take the sample while genuinely idle.

Only then bisect: disable one plugin, measure 30s, re-enable, next. Tedious and
reliable. The honest unknown is whether the cause is even ours to fix; it may be
upstream Noctalia, in which case the answer is a patch or nothing.

### 2. Qt startup on every workspace keypress (~25ms, deferred)

Every workspace keybind in `config.kdl` spawns `noctalia-shell ipc call ...` to deliver
about 30 bytes. That binary is a full Qt/QML ELF, so the 22-27ms is Qt6 dynamic linking,
not the IPC. Calling `quickshell ... ipc call` directly costs the same, confirming it.

niri keybinds can only run a built-in action or `spawn` a program, so a messenger process
is unavoidable. The fix is to make the messenger small: the plugin opens a Quickshell
`SocketServer`, and the keybinds spawn a tiny writer instead. About 25ms becomes ~3ms.

Deferred because the payoff is ~22ms of a ~180ms switch (roughly 12%) against real
surface area:

- a socket path plus a lifecycle that survives shell restarts, which are frequent
- a small client binary that has to exist in the system packages
- rewriting ~20 keybinds in `config.kdl`, which needs a rebuild

Worth building if item 1 turns out to be upstream and unfixable, since it then becomes
the best remaining lever. Not worth it first.

## Closed by decision

- **Wheel cooldown stays at 150ms.** `Mod+WheelScrollDown/Up cooldown-ms=150` in
  `config.kdl` discards wheel ticks that arrive inside the window, which is why
  deliberate scrolling can feel like it dropped an input. That is the cost of one flick
  meaning one lane instead of eight. Feel was chosen over throughput on 2026-08-10;
  the symptom is understood and accepted, not a bug to chase.
- **Process-per-action stays.** A switch is 2 + N process spawns because every action is
  its own `niri msg`. Batching or holding one connection open would save ~15ms of a
  ~180ms switch and give up the ordering guarantee: niri accepts concurrent connections
  and can process them out of order, which already put focus on the parking output once
  (see the note above `runSerial` in `plugin/Main.qml`). Correctness bought with a real
  bug is expensive to buy twice. Revisit only if niri gains a batch/transaction IPC, at
  which point it is free.

## Not ours to fix

niri sits at 100-150% of a core compositing 3840x2160 with continuously repainting
windows, and there is no knob for that. Some of the residual "not perfectly smooth" is a
loaded compositor, and the target should be set accordingly.

Worth a look someday: the 20% niri spends while workspaces are parked is compositing the
Virtual-1 parking output for clients nobody is looking at. Parked windows keep receiving
frame callbacks because the parking output is a real enabled output, so hidden workspaces
are not actually idle. Whether niri can be told to skip rendering an output with no
viewer is an upstream question.

_Amended 2026-09-04: the parking output is DP-1, a forced connector on the 5080, since
2026-08-18 (`niri.nix`, `config.kdl`); Virtual-1 is gone. The question stands._

## Measurement notes (read before re-measuring)

Instruments that worked, and traps that cost time:

- **Use `niri msg event-stream`** piped through a `date +%s%N` prefixer for anything
  timing-sensitive. It is the only instrument here with real resolution.
- **`grim` is too slow to sample animations**: ~160ms per frame even on a small crop at
  4K. It cannot catch a 200ms transition. `gpu-screen-recorder` could not find a DRI
  device in this environment, so video capture was unavailable.
- **Use `open-overview` / `close-overview`, never `toggle-overview`**, and check with
  `niri msg -j overview-state`. Toggle parity is impossible to track across commands and
  it caused several screenshots of a closed overview that were assumed to be open.
- **`dotool` is installed and silently does nothing** on this setup despite the user
  being in `input` and `uinput` (as of 2026-08-10). _Amended 2026-09-04: `niri-session.nix`
  now ships dotool as the working uinput injector for the niri-control skill and voxtype's
  fallback; not re-tested against this measurement._ Pointer-driven states (hover) cannot
  be exercised; verify them by temporarily forcing `visible` and restoring afterwards.
- **For pixel measurement**, `grim -g` then `ffmpeg -f rawvideo -pix_fmt rgb24` and a
  perl scan. Use *weighted centroids*, not bounding-box thresholds: antialiased shapes
  at scale 1.5 make bbox edges lie by a pixel, which is enough to invent a defect that
  is not there or hide one that is.
- **Plugin settings writes are not a cost.** `settings.json` is 322 bytes and the save is
  debounced 800ms.
- **niri has no `animations` block** in `config.kdl`, so switching uses niri's default
  workspace-switch spring. That spring's visible travel is what the ~100ms of compositor
  work in the table is spent on.
