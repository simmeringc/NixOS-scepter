# 2026-08-19_agent-harness-consolidation.md: one Claude harness, not nine

> Dated by when it was first written, like everything in `backlog/`; edited in place as the
> work is decided and done, and it leaves `backlog/` entirely once it starts. Nothing here
> is committed work. The counts below were taken the day this was written and are the one
> thing in this file that ages.

## The problem

Claude Code roots a `.claude/` directory at whatever directory a session is started in. That
directory becomes the "project", and it accumulates the tool's own state there: permission
grants, scheduling locks, session history, and sometimes real authored content like skills and
commands.

Exactly one of those is intended — `~/.claude`, the primary harness, which this repo already
manages in part from `modules/features/ai/claude/`. **Nine exist.** The rest were created by
starting sessions somewhere other than a project root, and they range from a single lock file
to directories holding work worth keeping.

The goal: fold what matters into the primary harness (declared in this repo where it can be),
delete the rest, and stop producing new ones.

## What is out there (counted 2026-08-19)

| Path | Holds | Category |
|---|---|---|
| `~/.claude` | `CLAUDE.md`, `commands/`, `scripts/` as nix-store symlinks, plus sessions, projects, plans, tasks, plugins, caches, credentials, `settings.json` | **the target** |
| `~/.buzz/.claude` | `skills/` | authored |
| `~/nixos/.claude` | `settings.local.json` (grants `Bash(perl *)`) | grant |
| `~/nixos/subsystems/.claude` | `scheduled_tasks.lock` | pure stray |
| `dev_local/projects/Pinescripts/.claude` | `scheduled_tasks.lock` | pure stray |
| `dev_local/projects/SierraChart-dev/.claude` | `commands/`, `hooks/`, `session-history/`, `settings.local.json` | authored |
| `dev_local/projects/roadmap_handbook/.claude` | `settings.local.json` | grant |
| `dev_local/projects/SMM-algo-ninatrader/.claude` | `commands/`, `prompt_archive/` | authored |
| `dev_local/projects/SMM-algo-pinescript/.claude` | `commands/`, `prompt_archive/` | authored |

Note what the primary already is: only `CLAUDE.md`, `commands/` and `scripts/` are declared
and symlinked out of the store. Everything else in `~/.claude` is undeclared runtime state,
including `settings.json` — which is deliberate (the app rewrites it, so policy
is pinned in `/etc/claude-code/managed-settings.json` instead).

## The three categories, and what merging means for each

1. **Authored content** — `skills/`, `commands/`, `hooks/`, `prompt_archive/`. The only part
   actually worth merging, and the only part where a decision is needed per item: is it
   *global*, in which case it belongs in `modules/features/ai/claude/` and gets declared here,
   or genuinely *project-scoped*, in which case it is that project's content and should be
   committed **in that project's repo** rather than sitting untracked beside it. "Stray" and
   "project-scoped" look identical on disk; the difference is whether anyone chose it.
2. **Permission grants** — `settings.local.json`. Either promote the ones worth keeping into
   the declared managed-settings policy, or accept losing them and re-approve on demand. There
   are three of these and they are individually trivial; the question is whether a per-project
   allowlist is a thing this setup wants at all.
3. **Pure runtime** — locks, session history, caches. Delete. Nothing here is authored and
   nothing is worth a decision.

## The dangling ignore machinery

Deleting the directories is the easy half. The mechanisms that hide them are scattered and
undeclared:

- **`~/nixos/.git/info/exclude`** carries ten tool-written patterns (`scheduled_tasks.lock`,
  `scheduled_tasks.json`, `routines/.state/`, `worktrees/`, `checkpoints/`, `mailbox/`,
  `agent-registry.json`, `agent-memory-local`, `first-run`, `assistant-daemon-state.json`).
  Untracked, unreviewable, and it grows a line each time the tool invents a new state file.
- **It is not applied consistently.** The other three git repos that contain a `.claude/` have
  zero such patterns, so the same stray state is hidden in one repo and would be visible in
  another.
- **`~/.config/git/ignore`** is a loose file holding `**/.claude/settings.local.json`. No
  module declares it, so it is undeclared machine state of exactly the kind this repo exists
  to eliminate. If a global rule is wanted, **`programs.git.ignores` exists in the pinned
  home-manager and writes that exact path** (`modules/programs/git.nix`), so it can be
  declared rather than left loose.

**The catch that any plan has to answer:** the tool writes `.git/info/exclude` itself, so
removing those lines is not durable. Deciding to strip them means deciding what happens when
they come back — accept the churn, or leave that file to the tool and stop treating it as ours.
The current settled position is the latter: it is fine for the tool to hide its own state,
because the risk being managed is *shipping* harness information, not seeing it locally.

## Preventing new ones

Launch sessions at project roots. On 2026-08-19 all nine running Claude sessions had their
working directory set to `nixos/subsystems` rather than `nixos`, which is exactly why a stray
appeared there. `~` is not the answer either: `~/.claude` is already the global config, so
starting a session there would mix project state into the directory holding `CLAUDE.md`, the
skills and the commands.

## Why this is backlog and not a subsystem

No code, nothing started, and every decision above is unmade. It graduates to `subsystems/`
only if it turns out to need a plan, results and evidence rather than one afternoon.
