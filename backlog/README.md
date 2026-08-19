# Backlog

Candidate work: captured so it is not lost, and deliberately **not** scheduled. Nothing
here is committed work, and an item sitting untouched for months is the expected outcome
rather than a missed deadline. That is what makes this a backlog and not a to-do list.

## What belongs here

The boundary against the other two homes for prose in this repo:

- **Not started → here.** An idea, a candidate app, an architecture question, a plan that
  has been argued but not begun.
- **Started, and outliving a single writeup → `subsystems/<name>/`.** When an item is
  picked up and grows a plan, then results, then evidence, it leaves this directory. See
  `subsystems/README.md`.
- **Explains the repo rather than the machine → `README.md`.**

An item leaves by moving, not by being copied. A backlog entry that also exists as a
subsystem record is two documents disagreeing about what has been done.

## The set

- `2026-06-21_recommendations.md` — apps, tooling and hardening to consider. Dated,
  because it is a snapshot of what looked worth doing that day; done items are struck
  through in place rather than deleted.
- `2026-08-13_macos-app-migration.md` — the macOS-to-Linux application and capability gap
  map. One section per application, each with a verdict, the Linux answer, the
  alternatives rejected, and the wiring it would need.
- `future-considerations.md` — architecture and organization questions worth revisiting,
  with the current thinking captured so a later pass does not start cold. Undated, because
  it is maintained rather than superseded.
- `staged-rollout.md` — the advanced layers (declarative disks, secure boot, ephemeral
  root), the order they land in, and why the order exists. Undated: steps are struck off in
  place. `README.md` §7 points here.

### Keeping this list true

Same rule and the same reason as `subsystems/README.md`: the root README used to carry
this list, it drifted, and a list next to the files it names is checkable where a list in
another document is not. **A new backlog file and its row above land in the same commit.**
Rows are sorted the way `ls` sorts, so this must print nothing:

```sh
cd ~/nixos/backlog
diff <(ls *.md | sed '/^README.md$/d') <(sed -n 's/^- `\([^`]*\)`.*/\1/p' README.md)
```

Naming and dating rules are global, in `~/.claude/CLAUDE.md`. In short: a file that
records a moment is dated and written once; a file maintained to stay true is not.
