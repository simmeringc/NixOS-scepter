# Global instructions

These apply to every project. Project-specific rules live in that project's own
CLAUDE.md. For the nixos config those rules are in `~/nixos/README.md`; read it when
working in that repo.

This file is managed by Home Manager from the nixos repo. Edit it at
`modules/features/ai/claude/CLAUDE.md` and rebuild; the copy at `~/.claude/CLAUDE.md`
is a read-only symlink.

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
