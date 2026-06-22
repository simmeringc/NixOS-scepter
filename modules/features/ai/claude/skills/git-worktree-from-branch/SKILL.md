---
name: git-worktree-from-branch
description: Enforce that every worktree is created from the CURRENT checked-out branch, never from origin/main or the repo default. Use whenever creating, entering, or working in a git worktree ("worktree", "work tree", "let's worktree off here", EnterWorktree). Verifies the base after creation and corrects it if any tool or default based the worktree somewhere else.
---

# Worktree from current branch — always

Worktrees MUST branch from the branch the session is currently on. Never from `origin/main`, never from the repo's default branch, never from anything else — unless the user explicitly names a different base in the same breath.

Why this exists: Claude Code's `EnterWorktree` default (`worktree.baseRef: "fresh"`) silently branches from `origin/<default-branch>` (origin/main), ignoring the checkout. On 2026-06-09 this based a client staging feature on main while main and staging had diverged, contaminating a PR with foreign commits. The user has mandated: worktree = current branch, no exceptions.

## Procedure

**Step 0 — Record the intended base (before creating anything):**

```bash
git branch --show-current   # e.g. staging
git rev-parse HEAD          # the exact SHA the worktree must be based on
git status --short          # uncommitted changes do NOT carry into the worktree
```

If there are uncommitted changes the user wants in the worktree, commit them first (on a feature branch if on main/staging) or tell the user — a worktree from HEAD starts at the last commit.

**Step 1 — Ensure the setting that controls EnterWorktree:**

`~/.claude/settings.json` must contain:

```json
"worktree": { "baseRef": "head" }
```

`"head"` = current local HEAD = the branch you're standing on (this is the correct value; `"fresh"` is the origin/main default that breaks things). If the key is missing or set to `"fresh"`, fix it BEFORE creating the worktree.

**Step 2 — Create the worktree** (EnterWorktree as usual).

**Step 3 — VERIFY, do not trust:** inside the new worktree:

```bash
git rev-parse HEAD   # MUST equal the SHA recorded in step 0
```

**Step 4 — If the base is wrong** (any mismatch): exit and rebuild manually — do not proceed on a wrong base, and do not try to "fix it later" with merges:

```bash
# from inside the worktree session: ExitWorktree(action: "remove")
# then, in the main repo:
git worktree add .claude/worktrees/<name> -b <new-branch-name> <SHA-from-step-0>
# then: EnterWorktree(path: "<repo>/.claude/worktrees/<name>")
```

The manual `git worktree add <path> -b <branch> <sha>` form takes an explicit start point and cannot be redirected by any setting or default.

## Rules

- The recorded SHA from step 0 is the single source of truth for the base. Any tool output claiming a different base commit means step 4.
- Report the verified base to the user in the first message after creating the worktree: "Worktree based on `<branch>` at `<sha>` (verified)."
- If the user explicitly asks to base on something else (e.g. "worktree off main"), that overrides this skill — but say which base is being used either way.
- PRs from the worktree branch target the branch it was based on by default.
