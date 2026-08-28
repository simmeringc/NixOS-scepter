# 2026-08-15_niri-session-restore.md: carrying the session across a reboot

_Snapshot: 2026-08-15. Status: **SUPERSEDED and turned OFF on 2026-08-16.** The reboot in
the last paragraph happened; the restore ran and what came back was not worth having. This
page stays accurate about what was built and why, and is still the reference for the four
traps at the bottom. For what the reboot proved and what replaces this, read
[2026-08-16_session-recovery-plan.md](2026-08-16_session-recovery-plan.md) first._

_Original status line, kept as written: LANDED and running, ONE THING UNVERIFIED. Seven commits
(`d3e8416`, `9aafd8e`, `10541ac`, then the fixes `4260253`, `5868bd1`, `0712798`,
`1201e58`) turned the existing preset tool into three jobs: hand-saved presets, a session
that snapshots itself and comes back at login, and a reopen-the-last-closed-window stack
on `Mod+Shift+T`. Everything here has been exercised in a live session and has 42 hours
of uptime behind it. **The login restore itself has never run after an actual reboot**,
because this machine has not rebooted since it landed. Subject:
`modules/features/desktop/niri/workspace-layout/` and the terminal and window binds in
`modules/features/desktop/niri/config.kdl`._

## What exists now

`wslayout` was already the observer and preset tool. It now carries three things over one
capture format and one restore path:

| job | trigger | state lives in |
| --- | --- | --- |
| named presets | `wslayout capture/restore <name>` | the repo, `workspace-layout/presets/` |
| the session | a 2-minute timer, restored at login | `~/.local/state/wslayout/session.json` |
| the reopen stack | `Mod+Shift+T` | `~/.local/state/wslayout/undo-stack.json` |

Three user units, all gated to niri and bound to `graphical-session.target`:

- `wslayout-track.service` follows `niri msg event-stream` and keeps a record per live
  window, so closing one moves that record onto a 20-deep stack. It has to be a daemon:
  by the time niri reports `WindowClosed` the process is gone, `/proc` with it, and
  nothing is left to say what the window was.
- `wslayout-session-save.timer` snapshots every workspace every two minutes.
- `wslayout-session-restore.service` puts the snapshot back once, per login.

The session snapshot is deliberately **not** a preset. Presets are authored config and
live in the repo working tree; a file a timer rewrites every two minutes would leave the
tree permanently dirty. The name `session` is reserved and resolves to state instead.

## The ceiling, stated plainly

Wayland has no session-management protocol. No compositor can ask a client to serialise
itself, and niri exposes none (checked the binary for `xdg_session_management` and
friends: nothing). So nothing here restores what was *inside* a window, and any tool
claiming otherwise is relaunching things and hoping.

What does come back: every window, on the right lane of the right workspace, in the right
column, at the right size, started by the command that made it, with terminals in the
directory they were in. What is inside a window is the application's own business. A
browser restores its tabs because browsers do that; an editor restores its buffers if it
was told to.

Terminals are the case that mattered, and the fix was upstream of the tool: `Mod+Return`
now spawns `ghostty --gtk-single-instance=false`. A single-instance terminal serves every
window from one process, so all of them report one pid and one argv, and nothing can tell
which window was in which directory. Separate processes cost roughly 350MB at ten
terminals against 30GB. The foreground *program* is deliberately not captured, only the
directory: re-running an arbitrary command at login is not undoable, and nothing here can
tell `lazygit` from `ssh prod` or a half-finished rebase. A terminal launched with `-e`
already carries its command in argv and restores it.

A multiplexer was considered and rejected. niri already is the multiplexer: the Monitoring
workspace is btop, sensors and nvtop tiled in a grid, which is what panes are, with real
windows and no second keybinding layer. zellij was removed on purpose in `b7a1f6a` and
putting it back would duplicate the compositor. It would also not help: it restores what
is inside terminals, not which windows were on which workspace.

## Runtime evidence

Measured 2026-08-15, 42 hours after the units started.

| fact | value |
| --- | --- |
| `wslayout-track` uptime | since 2026-08-14 01:26, **0 restarts** |
| snapshots in the last 24h | 715 (720 possible at 2-minute cadence) |
| snapshot warnings or failures in 24h | none |
| snapshots skipped as empty | 0 |
| reopen stack | at its 20-entry cap, so it is collecting real closes |
| capture cost | ~0.24s for 15 windows |
| full restore cost | ~2.9s to spawn, bind and place 3 terminals |

## Verified, and the one thing that is not

Exercised live, on this machine, with the installed binary:

- Close a terminal sitting in `~/nixos/docs` at column 2, press reopen: it returns on the
  same lane, same column, same size, same directory.
- Delete a three-terminal lane entirely and restore its preset: three terminals spawn with
  their own directories and land in columns 1, 2, 3 in order, in 2.9s, with all 15
  pre-existing windows untouched.
- Run `wslayout-session-restore.service` exactly as login will: 16 of 16 windows placed
  across all four workspaces, exit 0, layout unchanged afterwards.
- A second run reports "already restored this login" and still exits 0.

**Not verified: an actual reboot.** Uptime is 5 days; the units landed 42 hours ago. Every
step up to the login is proven, but the login path itself only proves out on a restart.
The first reboot will reopen everything, including Steam and ten terminals. That is the
feature working, not a fault, but it will be the first time it happens.

## Traps, so nobody re-lands them

Four defects were found during this work, three of them pre-existing in the preset tool
and made dangerous by wiring it into login. All are fixed; all are worth knowing before
touching this code.

**A window does not always own the pid niri reports for it.** Every X11 window reports the
`xwayland-satellite` pid, not its own, so Godot and Steam both captured as
`xwayland-satellite :0 -listenfd ...` and a restore would have spawned a second X server.
A single-instance application reports one pid and one argv for every window it serves.
Anything deriving per-window state from `/proc` must reject both cases; capture now does,
and falls back to the workspace entry.

**niri stores a pixel size as FIXED and a percentage as a PROPORTION,** and this one did
visible damage. Hidden workspaces park on the 682x512 virtual output. Sizing a lane in
pixels while it is parked pins the window to virtual-output dimensions, and the pin
survives the move back, so every workspace came up with windows 450px tall on a 1440px
monitor. A parked lane must get a proportional width and `reset-window-height`, never
pixels. Related: a niri percentage is a share of the usable strip, so converting pixels to
one is `(w + gaps) / (output_logical - gaps)` with gaps=16, not `w / output`. The naive
form reads 46.5 where the answer is 50 and shrinks a window slightly on every round trip.

**A restore must not claim windows it was not given.** Matching on `app_id` alone let a
restore reach out and drag in any window of the same application from anywhere on the
machine. Restoring a three-terminal preset whose own terminals had been closed emptied
three unrelated lanes of theirs instead of spawning anything, mid-session, on a live
workspace. A live window now qualifies only if this restore spawned it, or it already sits
on a lane the preset owns, or it still carries the exact title the preset recorded.

**A spawn that fails is silent.** The desktop-entry fallback called `gtk-launch`, which is
not installed here. niri spawns the command, it fails, and nothing reports it anywhere.
That became load-bearing the moment X11 windows started falling back on purpose. The
`Exec` line is read out of the entry at capture time now and spawned directly, with the
field codes dropped, and an absolute store path that no longer exists falls back to its
program name so PATH can answer after a GC.

The recovery lesson from the same afternoon: the 2-minute autosave will happily snapshot a
broken layout and overwrite the good one. `session.json.prev` is the single-generation
backup that saved it. Before debugging a bad restore for more than one timer tick,
`cp ~/.local/state/wslayout/session.json.prev ~/.local/state/wslayout/session.json`.

## Decisions taken deliberately

- **Reopen does not switch workspaces.** A window whose lane belongs to a hidden workspace
  goes back where it lived and waits there; focus follows only when the lane is already on
  screen. Pressing a key to un-close a window should not move you somewhere else. The cost
  is the column position in that case, because `move-column-to-index` acts on the focused
  column and restoring it would cost the exact switch being avoided.
- **Loose lanes parked on `Virtual-*` are still refused as restore targets.** A workspace's
  lane is parked because its workspace is hidden and the plugin brings it back; a loose lane
  has nobody to bring it back and a window sent there is stranded off-screen.
- **Saving is polled, not hooked to logout.** A user service at logout races niri going
  away, and a snapshot taken after the compositor stops answering IPC is worth nothing.
- **Applications opened more than once are spawned one at a time and claimed as they
  appear,** capped at 1.5s each. Two terminals are indistinguishable by `app_id` and a
  fresh window has not settled on its title, so without it the terminal restored for one
  lane lands on another and the captured directory goes to the wrong window. Anything
  unique is left to the matcher, which keeps a slow application off the critical path.

## Open

1. **Reboot and watch the login restore.** The one unproven step. Worth having
   `journalctl --user -u wslayout-session-restore.service` ready on the first try.
2. **Godot exited during the 2026-08-14 session and nobody knows why.** It was alive after the
   size repair pass and gone by the next snapshot; nothing in this code closes windows,
   and the repair skipped Godot by name. Still not running as of this snapshot. If it
   recurs on a workspace switch or a size change, that is a real lead and this note is the
   record that it happened once.
3. **The reopen stack survives a reboot.** `Mod+Shift+T` right after a restart will
   reopen something closed before it. Chrome behaves the same way with tabs, so this is
   left alone deliberately, but it is worth knowing before it surprises someone.
4. **Two generations of snapshot, not one,** if a bad autosave ever bites again. `.prev`
   was enough this time because the damage was noticed inside two minutes.
5. **The gaps constant is hardcoded at 16** in the percentage math, which is the niri
   default and what `config.kdl` uses today. A `gaps` line added to `layout {}` there must
   be mirrored in `wslayout.sh`, and the comment at that constant says so.

Adjacent and unstarted: `subsystems/window-management/workspaces/2026-08-14_niri-workspace-improvements.md` covers making lanes
deliberate (walk limits, `Hyper+N`). Nothing here depends on it and it does not depend on
this.
