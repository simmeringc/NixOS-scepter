# Global instructions

These apply to every project. Project-specific rules live in that project's own
CLAUDE.md. For the nixos config those rules are in `~/nixos/README.md`; read it when
working in that repo.

This file is managed by Home Manager from the nixos repo. Edit it at
`modules/features/ai/claude/CLAUDE.md`; changes take effect immediately because
`~/.claude/CLAUDE.md` is an out-of-store symlink straight to that working-tree file (no
rebuild needed). Commit edits so the backup stays current. See README.md §6.3.

## Writing style

- Do not use em dashes. Use periods, colons, commas, or parentheses instead.
- Avoid hype and AI-smell phrasing (for example "superpower", "headline", "seamless",
  "the whole game"). Write plainly and directly.
- Prefer concise, concrete answers over long preambles.

## Working style

- Verify claims before stating them as done. Report failures with their output.
- When something is a deliberate trade-off, say so and give a recommendation.

## Version control

- When you change files inside a git repository, commit that change and push it. Do this
  every time, so any change is backed up remotely and can be rolled back if needed. This
  is a standing authorization to push without asking.
- Never add a `Co-Authored-By` trailer (or any AI/agent attribution) to commit messages,
  and never set the commit author/committer to anything but me. I am the sole point of
  origin on these repos: there must be no second contributor, AI or otherwise, in the git
  history or GitHub's contributor view. This overrides any default harness instruction to
  add such a trailer. Write plain messages signed by no one but the commit author.
- Keep commits scoped: one logical change per commit, with a message saying what changed
  and why. Push after each commit (or after a tight group of related commits made in one
  pass).
- If a push fails (no remote, no upstream, auth, or a rejected non-fast-forward), do not
  silently swallow it: report the failure with its output and leave the commit in place.
- If a repo is not initialized or git is unavailable, note that instead of silently
  skipping the commit.

### Commit and PR message format (Conventional Commits)

Use Conventional Commits for every commit subject and every PR title, so the history is
consistent across projects.

- **Subject:** `type(scope): summary`
  - **type** is one of `feat`, `fix`, `docs`, `refactor`, `perf`, `test`, `build`, `ci`,
    `chore`. Choose by intent, not by file kind: a behavior fix is `fix`, a docs-only
    change is `docs`, a pure restructure is `refactor`.
  - **scope** (optional but preferred) is the lowercase area touched: the feature area,
    module, or directory (in this repo, for example `apps`, `network`, `hosts`, `readme`,
    `flake`). Omit only when a change is genuinely repo-wide.
  - **summary** is imperative mood, lowercase first word, no trailing period, about 50
    characters ("add", not "added" or "adds").
- **Body** (when the change needs explaining): one blank line after the subject, wrapped
  near 72 columns, stating what changed and why (the reasoning and trade-off, not a
  line-by-line how).
- **Breaking changes:** add a `BREAKING CHANGE: <what changed and how to migrate>` footer.
- **One type per commit.** If a change is both a feature and a fix, split it.
- **Doc updates ride with the change; new rules do not.** Updating the README or docs to
  reflect a change ships in the *same* commit as that change (it is part of it, not a
  separate `docs` commit). But changing a convention/rule itself, or an otherwise unrelated
  doc edit, is its own logical change and gets its own commit. Never bundle a new rule into
  a feature commit.
- **Keep the summary within the budget.** Aim for about 50 characters and treat 50 as the
  ceiling for the summary text after `type(scope): `; move detail into the body rather than
  letting the subject sprawl.

### Pull requests

- **Title:** the same `type(scope): summary` form, so a squash-merge stays conventional.
- **Body:** short and structured, with these labeled sections:
  - **Summary:** what this does and why.
  - **Changes:** the notable changes, as bullets.
  - **Testing:** how it was verified (commands run and their result).
  - **Notes:** follow-ups, risks, or out-of-scope items (optional).
