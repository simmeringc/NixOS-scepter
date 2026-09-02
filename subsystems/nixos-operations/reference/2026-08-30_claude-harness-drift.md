# 2026-08-30_claude-harness-drift.md: why `.claude/` strays come back

_Snapshot: 2026-08-30. Status: **the gate is live and the repo is clean; the rule it serves
is unenforced and drifts.** Written after a check found zero `.claude/` in the repo while
three sessions were running inside `subsystems/system-settings/`. Touches
`.githooks/pre-commit` (gate 1f) and `modules/features/dev/git.nix` for the `includeIf`
that installs it. The consolidation procedure below existed only in harness memory until
this document._

## The rule, and the one thing enforcing it

One Claude harness at `~/.claude`; zero `.claude/` anywhere in this repo. Sessions launch at
`~` and reach into the repo from there. That reverses the earlier "launch at project roots,
never `~`" rule by an explicit decision on 2026-08-22.

`ee415c5` (2026-08-22, `build(hooks): refuse .claude/ directories in the tree`) added gate 1f
to `.githooks/pre-commit`, and it is the whole mechanism:

```sh
STRAYS=$(find . -name '.claude' -not -path './.git/*' | head -3 || true)
[ -z "$STRAYS" ] || fail ".claude/ in the tree: $STRAYS ..."
```

Two properties are deliberate and both are still right. It runs `find` rather than reading
the index, because `.git/info/exclude` carries tool-written `**/.claude/...` patterns that
make a stray invisible to `git status`. And it tests existence rather than staging, because
the invariant is that the directory is not there at all, not that it stays unstaged.

The gate reaches this repo only. `~/.config/git/config` scopes it, from
`modules/features/dev/git.nix:27`:

```
[includeIf "gitdir:~/nixos/"]
	path = "/nix/store/...-hm_gitconfig"
```

Every other repository on this machine has `core.hooksPath` unset — deliberately, per the
comment in that module: a global `hooksPath` would silently disable other repos' own hooks.

## Why the gate does not keep the rule

**It fires at `git commit`. Nothing fires at session launch.** Between commits a `.claude/`
can sit in the tree for hours. The deeper problem is that the gate polices the *artifact*
while the thing that produces it — a session rooted inside the repo — is unpoliced and
carries on.

On 2026-08-30 the two came apart completely. A sweep of the whole repo for anything named
`.claude` returned nothing; no commit on any ref had ever carried such a path; the only
hidden directories in the tree were `.git` and `.githooks`. At that same moment three live
sessions had their working directory set to `~/nixos/subsystems/system-settings` and two more
to `~/nixos`.

**A clean tree is not evidence the rule holds**, and it was read as exactly that before the
process check was run.

## Detecting drift

`find ~/nixos -name .claude` is the check that misleads. Use these three, ordered by how far
back they see.

1. **Live session working directories** — the only one that catches it while it is happening.

   ```sh
   for p in $(pgrep -f 'claude|\.claude-wrapped'); do readlink /proc/$p/cwd; done | sort | uniq -c
   ```

   Match on `claude|\.claude-wrapped`. Both `pgrep -x claude` and `pgrep -f claude` miss the
   wrapper this machine actually runs.

2. **Stray project stores** — one per launch root, persisting after the session exits.

   ```sh
   ls ~/.claude/projects/
   ```

   Anything besides the single `-home-simmeringc` is drift.

3. **`~/.cache/claude-cli-nodejs/`** — the durable record, and the only one that survives both
   the stray's cleanup and the store's removal. One path-mangled directory per launch root.

   ```sh
   ls -d ~/.cache/claude-cli-nodejs/-home-simmeringc-nixos*
   ```

## State on 2026-08-30

Cache entries show **the repo root plus 15 distinct subdirectories** used as launch roots
between 2026-08-08 and 2026-08-30:

```
docs                          modules-features-security-security-manager
modules-features-ai-claude    modules-features-trading
modules-features-ai-claude-commands   modules-flake
modules-features-gaming-game-focus    security-outputs-2026-08-16
modules-features-hardware     subsystems
subsystems-browsers           subsystems-documentation-maintenance
subsystems-color-management-tools     subsystems-recovery
subsystems-system-settings
```

`security-outputs-2026-08-16` predates the move of that tree under `subsystems/`, so the list
spans a path layout that no longer exists.

Two stray project stores were live, against the one-directory invariant set on 2026-08-23:

- `-home-simmeringc-nixos-subsystems-system-settings` — three sessions that day, one running
- `-home-simmeringc-nixos-modules-features-security-security-manager` — 2026-08-29

The repo itself was clean, and has been in every commit on every ref.

## State on 2026-09-02

Drifted again, and swept while parking the machine: four stray stores under
`~/.claude/projects/` named for paths inside this repo (`-home-simmeringc-nixos`, holding
only an empty `memory/`; `...-modules-features-ai-claude`, five transcripts and two sidecar
directories; `...-modules-features-security-security-manager`, one transcript;
`...-subsystems-system-settings`, three). Zero UUID collisions with the hub; nine transcripts
and two sidecars moved in, the empty memory directory and the four stores removed. One
live session at the time, rooted at `~`. The repo tree itself held nothing named `.claude`.
Hub afterwards: one store, 342 transcripts. The procedure below was followed as written,
with `DRY=1` first.

## Consolidating a stray store

Move its `*.jsonl` transcripts and sidecar directories into `-home-simmeringc`, then delete
it. This is safe because the filenames are UUIDs — verify zero collisions before moving — and
because `~/.claude/projects/` holds nothing but transcripts, sidecar directories and the
single `memory/`.

Two traps, both hit during the 2026-08-23 merge:

- **Enumerate with `find -print0`, not globs.** Under `set -e` a non-matching glob aborts the
  script in zsh.
- **These directory names start with `-`.** `mv` and `ln` read that as an option. Pass `--` or
  a path prefix.

**Do not reintroduce symlinks.** An interim scheme pointing each `nixos*/memory` at the hub
was built and torn out the same day: launching from `~` means the other directories should not
exist, rather than be papered over.

**Leave the ignore machinery tool-owned.** `.git/info/exclude` stays exactly as the tool
writes it, the tracked `.gitignore` gets no `.claude/` line (added in `96cb00b`, reverted in
`6c48593`, keep the net at zero), and `~/.config/git/ignore` is untouched.

**`scheduled_tasks.lock` is a mutex, not a job.** It stops several sessions sharing one project
directory from firing the same task twice. Never delete one whose pid is alive; gate 1f blocks
every commit in the repo while the stray sits there, so exiting the owning session is the fix.

## What is not closed

**Nothing acts at launch.** The candidate is a `SessionStart` hook refusing, or warning on, a
working directory under `~/nixos` that is not the repository root. That would move enforcement
from the artifact to the cause and make the periodic sweep above unnecessary. It is unbuilt and
undecided.

Until it exists, the checks in *Detecting drift* are manual and have to be run deliberately.
They are not a background guarantee, and the one-directory invariant has now drifted twice.

## Why there is no earlier document

`backlog/2026-08-19_agent-harness-consolidation.md` covered this ground and was deleted by
`ee415c5` on 2026-08-22, correctly: per its own header a backlog file leaves once the work
starts. Recover it with `git show ee415c5^:backlog/2026-08-19_agent-harness-consolidation.md`,
but **do not treat it as the procedure.** It is the pre-work plan, and its "Preventing new
ones" section argues that `~` is the wrong launch directory — the opposite of the rule adopted
three days later. The actual consolidation ran on 2026-08-23, a day after that file left the
repo, so nothing here ever recorded how it was done. That gap is what this document closes.
