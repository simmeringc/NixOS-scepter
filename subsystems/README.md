# Subsystems

A **subsystem** is one coherent piece of this machine, sitting inside the system
alongside its peers and owning a concern end to end. This directory holds each one's
*record*: the plans that specify what its modules must do, the results of building
them, and the evidence gathered from this hardware. The code itself lives in
`modules/features/`.

A subsystem is made of **modules** — single `.nix` files, each declaring one area of
functioning. Usually several: window management spans 25 files under
`modules/features/desktop/niri/`. Sometimes one, when one module is all the
organizational obligation takes; the split is by concern, not by count. Sometimes none
yet, which is what `adjutant/` is: a plan with no code under it.

A module is a unit of implementation and moves freely. A subsystem is a unit of
responsibility and changes name only when what the machine is responsible for changes.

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

## The eleven

`security/` · `color-management/` · `window-management/` · `storage/` · `adjutant/` ·
`typography/` · `recovery/` · `remote-desktop/` · `nixos-management/` · `app-design/` ·
`boot/`

The annotated list, with what each document covers and its current status, is
**README.md §11**. It is the single source so this file cannot drift out of date;
naming and dating rules for everything here are global, in `~/.claude/CLAUDE.md`.
