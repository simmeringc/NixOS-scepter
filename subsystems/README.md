# Subsystems

This directory holds one **record** per subsystem: the plans that specify what its modules
must do, the results of building them, and the evidence gathered from this hardware. The
code itself lives in `modules/features/`.

**System, subsystem and module are defined in `README.md` §4**, including why a subsystem may
be made of twenty-five modules, of one, or of none yet — which is what `adjutant/` is. That
definition is not repeated here. The one part of it to carry into this directory: a module is
a unit of implementation and moves freely, while a subsystem is a unit of responsibility and
changes name only when what the machine is responsible for changes. Renaming a folder here is
therefore a larger act than moving a `.nix` file.

## What lives here, and what does not

These are not commentary. The plans are specifications the modules are built against,
the outputs and measurements are evidence about this specific hardware, and both are
read and written by tooling rather than only by people — Airlock writes
`security/outputs/airlock/` by name.

There are exactly three homes in this repo for prose, and every piece of writing belongs
to one of them:

- **`README.md`** — how the repo itself works. Maintained, undated, the source of truth.
- **`subsystems/<name>/`** — the record of one subsystem, here.
- **`backlog/`** — work not started, captured but not scheduled.

The test for this directory: **does the work outlive a single writeup?** When it
accumulates a plan, then results, then evidence, and a reader needs the whole thread
rather than one page, it belongs here. If it has not started, it is backlog. If it
explains the repo rather than the machine, it is the README.

The root `README.md` does not describe individual subsystems. It points here, and this
file is the only index. Naming and dating rules for everything under this directory are
global, in `~/.claude/CLAUDE.md`.

## The set

One line per subsystem, saying what it is responsible for. **Status does not live here.**
Every document opens with its own status block, and that block is the only copy — a status
repeated in an index is a status that goes stale while the document it describes is
correct.

- `adjutant/` — a resident system AI: voice, face, and the mind behind them.
- `app-design/` — the house style for the desktop applications written here, one
  directory per stack.
- `boot/` — how this machine starts, and how the menu that starts it is read.
- `color-management/` — display color on the wide-gamut panel: the clamp, the matrices,
  and the measurements they were derived from.
- `display-management/` — the outputs: what panels exist, where they sit, what scale they
  run at, what they show, and who else is watching them.
- `keybinds/` — every layer between a keypress and an action: the remap, the compositor
  binds, the read-only listeners beside them, and the cheatsheet that renders it all.
- `nixos-management/` — what this system is made of and where it has been: generations,
  store, flake pins, package lookup.
- `notifications/` — one funnel for every user-facing event on this desktop.
- `recovery/` — carrying a session across a reboot, in three layers: the compositor
  layer, the application layer, and the work layer.
- `remote-desktop/` — driving this desktop from another machine, over the tailnet.
- `security/` — the endpoint posture in four parts: the endpoint itself, the OS update
  lifecycle, the data ingest door, and application confinement.
- `storage/` — where the data lives, how it is encrypted, and what copies of it exist.
- `typography/` — what text this machine has and how it renders.
- `weather/` — what this machine knows about the sky, and how it knows without ever being
  asked where it is.
- `window-capture/` — screenshots, recording, and the in-game overlay question behind them.
- `window-management/` — the niri desktop: lanes, layout, and the rules that place a window.

### Keeping this list true

An earlier version of this file named no subsystem at all, on the argument that a list
here would go stale and the directories cannot lie. It was replaced because the list it
deferred to — an annotated roster in the root README — went stale in exactly the way it
predicted: two subsystems existed for a day with no entry, and every entry carried a
status that had to be updated in two places.

So the list is here, next to the directories it names, and it is checkable. **A new
subsystem's directory and its row above land in the same commit.** Rows are sorted the
way `ls` sorts, so the two can be compared directly, and this must print nothing:

```sh
cd ~/nixos/subsystems
diff <(ls -d */ | tr -d /) <(sed -n 's/^- `\([a-z-]*\)\/`.*/\1/p' README.md)
```

Output means one of two bugs: a directory with no row (the common one), or a row whose
directory was renamed or removed. Fix the file, not the check.
