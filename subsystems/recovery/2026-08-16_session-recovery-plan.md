# 2026-08-16_session-recovery-plan.md: what the first real reboot proved, and what to build instead

_Snapshot: 2026-08-16. Status: **this subsystem is still OFF**, and nothing in it is built;
this is the planning record for what replaces it. Subject:
`modules/features/desktop/niri/workspace-layout/`. The implementation it critiques is
described in [2026-08-15_niri-session-restore.md](2026-08-15_niri-session-restore.md),
which stays accurate about what was built and why._

> **Amended 2026-08-18: "every restart starts fresh" is no longer true, and this document
> asked the right question to get there.** The question below — restore the arrangement or
> restore the work — was answered "the arrangement, and only the arrangement". It is
> answered somewhere else, though: `niri-desktops` rebuilds the workspaces and their lanes
> EMPTY at every niri start, from the plugin's own settings rather than from a snapshot, so
> none of the five defects here can apply (all five are defects in restoring window
> contents). See [2026-08-18_desktop-scaffold-restore.md](2026-08-18_desktop-scaffold-restore.md).
> Everything below still stands for the window layer, which remains off.

> **Amended 2026-09-04: the scaffold restore is off too.**
> `my.desktop.niri.freshSession.enable = true` since 2026-09-03: when niri starts with no
> `desk:*` workspace, the plugin's lanes record is reset and the session opens one workspace
> holding one lane; a shell restart inside a running session keeps its lanes. See the
> 2026-09-03 amendment in [2026-08-18_desktop-scaffold-restore.md](2026-08-18_desktop-scaffold-restore.md).

## The reboot happened

That doc closed with one unproven step: the login restore had never run after an actual
reboot. It ran on 2026-08-15 at 20:26, nine seconds after niri came up.

```
wslayout[3129]: spawning 12 missing window(s)
wslayout[3129]: recreating lane Monitoring on Virtual-1
wslayout[3129]: recreating lane Recovery State on DP-3
wslayout[3129]: recreating lane SRGB on DP-3
wslayout[3129]: restored "session": placed 9 of 12 window(s), 3 unmatched
```

Exit 0, 2.9 seconds, outputs already settled. The mechanism works. What came back was
not worth having, and that is a design problem rather than a bug list.

Windows returned as empty shells sitting in `$HOME`. The Monitoring workspace came back
with two of its four tools running. One whole lane, `Recovery State`, took none of its
three windows, and an empty dynamic lane evaporates, so that workspace is simply gone.
A second named lane, `Adjutant`, is in the reopen stack and is likewise not on the
machine any more.

## What was actually verified, on the live session

Five defects. Each was confirmed against running state on 2026-08-15/16, not inferred.

**1. A shared terminal process erases its own windows' commands.** `launch_hint` scans for
pids serving more than one window and correctly refuses to attribute argv to any of them,
because one process cannot describe four windows. The consequence is that everything the
window was is discarded:

```
pid 5680  ghostty --gtk-single-instance=false -e nvtop      -> restored perfectly
pid 5355  ghostty --gtk-single-instance=false -e sh -c '…'  -> restored perfectly
pid 4426  ghostty                                            -> serves FOUR windows
```

btop and sensors were two of the four on 4426. Their `-e` commands were gone from the
snapshot long before the reboot. The two panes that survived are exactly the two that
owned their own process. The refusal is right; having nothing better to fall back on is
the defect.

**2. The loss is one-way and permanent per window.** In the track service argv is resolved
once, at window open, behind `if [ -z "${W_ARGV[$a]:-}" ]`. A window that opens into a
shared process is recorded bare forever, even after its siblings close and it becomes the
sole owner. The cwd flag is re-resolved on every event; argv never is.

**3. Nothing normalizes the spawn, so a restore recreates the condition that poisoned it.**
`Mod+Return` passes `--gtk-single-instance=false`. The restore path does not, and neither
does the workspace entry, which reads `Exec=ghostty --gtk-single-instance=true`. So a
snapshot holding bare `ghostty` respawns a single-instance server, every plain terminal
joins it, the next capture cannot read them either, and the next snapshot is worse. It is
a ratchet with no floor: each reboot loses a little more than the last, and it never
recovers on its own.

**4. A parked lane is measured in the wrong place, and the number is garbage.** A hidden
workspace's lane lives parked on `Virtual-1`, 682x512. The two-minute autosave measures it
there, where a ghostty column is squeezed to its ~651px minimum and therefore reads as
`wpct=100`. Restore applies that 100% as a proportion on the 2560-wide monitor, so the
Monitoring 2x2 grid returns as two full-width columns you scroll between. Heights are not
restored at all for a parked lane — `reset-window-height`, which is the deliberate and
correct fix from `1201e58`, because writing pixels there is what pinned windows to 450px
on a 1440px monitor. Correct, and it means a hidden workspace's row proportions are never
saved. Most workspaces are hidden most of the time.

**5. The autosave destroys the evidence needed to debug it.** `session.json` and
`session.json.prev` are one generation apart, which is two minutes. By the time a bad
restore is noticed, the good snapshot is gone. Both files had been rewritten 77 times
before anyone looked at them the morning after.

A sixth, smaller: the reopen stack's geometry is corrupt for floating windows. Entries
read `col=706 row=830 w=? h=?` and `col=1 row=2560 w=1440`, which is pixel values landing
in column and row fields when `pos_in_scrolling_layout` is null.

## The thing underneath all of it

`workspace-layout/presets/` contains one file, `.gitkeep`.

There is no authored definition of any workspace anywhere in this repo. The Monitoring
workspace was built once by hand from the `niri-control` skill's recipes and never written
down. It existed only as whatever the two-minute timer happened to catch, and the timer
was catching it squeezed onto a 682px screen with half its commands already unreadable.

That is the actual failure. Not the ratchet, not the parked measurement. Those are
consequences of trying to infer a workspace's intended shape from an observation of it,
taken at an arbitrary moment, in whatever state it happened to be in.

## The question to answer before building anything

**Is the goal to restore the arrangement, or to restore the work?** They are different
problems and the current design tries to serve both from one live snapshot, which is why
it does neither reliably.

- *Arrangement* is "Monitoring is btop, nvtop, sensors and bandwhich in a 2x2". It is
  known in advance, it never varies, and it should be declared and version controlled.
  Nothing about it needs observing.
- *Work* is "I had nine Claude sessions and a half-finished rebase". It cannot be
  declared, and Wayland cannot serialise it. What actually recovers it is already true
  without this subsystem: `claude --resume` has every session on disk, and a terminal
  reopening in its own directory covers most of the rest.

A terminal multiplexer was rejected in the prior doc for the wrong reason (that niri is
already the multiplexer). The right reason: **tmux does not survive a reboot either.** The
server is a process and dies with the machine. It buys nothing for the case in hand.

## Candidate improvements

Pick from these; nothing is committed. Roughly in dependency order, not priority order.

**R1. Declare the workspaces that have a known shape.** Authored presets, in the repo, for
Monitoring and anything else whose contents never vary. Restore by name at login. This
alone makes the Monitoring failure impossible, because nothing is inferred.
*Recommended, and the only one that fixes the real problem.*

**R2. Normalize every terminal spawn.** Force `--gtk-single-instance=false` on every
ghostty the tool spawns, and override the workspace entry so a launcher-opened terminal does
not create a server either. Stops the ratchet at the source. Cheap. *Recommended
regardless of what else is chosen, because it also fixes hand-opened terminals.*

**R3. Stop freezing argv at window open.** Either re-resolve when the shared-pid condition
clears, or capture argv at spawn time from whatever did the spawning rather than reading it
back off `/proc`. R2 makes this mostly moot; worth it only if terminals stay shareable.

**R4. Distrust parked geometry.** Refuse to overwrite a lane's stored width percentages
while it sits on a `Virtual-*` output, and carry forward the last unparked measurement
instead. Without this any snapshot-based approach keeps rotting hidden workspaces.

**R5. Keep more than one generation, and stop the timer during a restore.** Two minutes of
history is not history. Also worth a hard rule: never autosave over a snapshot that a
restore has not yet been judged against.

**R6. Fix the undo-stack field shift for floating windows.** Small, self-contained, and
currently writes nonsense into the stack.

**R7. Split the subsystem in two.** Presets (declared, authored, restorable by name) and
the reopen stack (live, within-session, no persistence across a reboot) are the two pieces
worth keeping. The session snapshot is the piece that does not work, and deleting it is a
legitimate outcome of this plan.

The honest minimum is R1 + R2. The honest maximum is R7, where the session snapshot goes
away entirely and this subsystem becomes "declared layouts plus an undo key".

## What is off right now, and how to turn it back on

`my.desktop.niri.sessionRecovery.enable = false` in `modules/hosts/nixos-scepter.nix`, which gates
all three user units (*since 2026-08-18 only the first two; the tracker moved to its own
gate — see the amendment below*):

| unit | what stops |
| --- | --- |
| `wslayout-session-save.timer` + `.service` | the two-minute snapshot |
| `wslayout-session-restore.service` | the login restore |
| `wslayout-track.service` | the closed-window record behind `Mod+Shift+T` |

The `Mod+Shift+T` bind is removed from `config.kdl` with them, because without the tracker
it reopens whatever was closed before the last reboot, which is worse than doing nothing.

> **Amended 2026-08-17, rewritten 2026-09-04: the chord collision recorded here is gone.**
> At the time, `input/mac-keys.nix` job 5 mapped Super+Shift+T to Ctrl+Shift+T (reopen the
> last closed browser tab) upstream of the compositor, so a `Mod+Shift+T` bind would never
> have fired outside ghostty, and this note asked for a different chord. Job 5 is
> deliberately absent now, precisely so that Super+Shift+T reaches niri (the `mac-keys.nix`
> header says why). See [2026-08-17_application-session-recovery.md](2026-08-17_application-session-recovery.md),
> which also explains why turning this subsystem off never affected browser tab recovery in
> the first place.

> **Amended 2026-08-18, rewritten 2026-09-04: R6 and half of R7 are done.** The reopen
> stack is back, on **`Mod+Shift+T`** (`config.kdl`: `spawn "wslayout" "undo"`; it sat on
> Hyper+T while the mac-keys rewrite existed), fed by `wslayout-track` under its own gate
> (`my.desktop.niri.reopenClosed.enable`) so it no longer rides `sessionRecovery`. R6 — the
> undo-stack field shift for floating windows — turned out to be bash collapsing empty
> tab-separated fields, and the tracker's records are unit-separator delimited now. The
> session snapshot and its restore remain off, and R7's other half arrived from outside
> this module: the niri-desktops plugin rebuilds the workspaces and lanes empty at every niri
> start ([2026-08-18_desktop-scaffold-restore.md](2026-08-18_desktop-scaffold-restore.md)),
> which answers the question this document posed with "the arrangement, declared by its own
> bookkeeping — and only the arrangement."

Everything else stays: the `wslayout` CLI, the window (`wslayout gui`, which since
2026-08-29 execs `system-settings gui workspaces`, its section of the one System Settings
window), the workspace entry,
and the preset directory. Nothing runs on its own; capture and restore by hand still work,
which is what R1 needs anyway.

Existing state at `~/.local/state/wslayout/` is left in place rather than deleted. It is
the evidence this plan is written from. _Amended 2026-09-04: wiped by the 2026-09-03 root
reinstall; the directory holds only `undo-stack.json` and the presets link now._
