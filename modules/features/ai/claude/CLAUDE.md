# Global instructions

These apply to every project. Project-specific rules live in that project's own
CLAUDE.md (for the nixos config, that is `~/nixos/CLAUDE.md`).

This file is managed by Home Manager from the nixos repo. Edit it at
`modules/features/home/claude/CLAUDE.md` and rebuild; the copy at `~/.claude/CLAUDE.md`
is a read-only symlink.

## Writing style

- Do not use em dashes. Use periods, colons, commas, or parentheses instead.
- Avoid hype and AI-smell phrasing (for example "superpower", "headline", "seamless",
  "the whole game"). Write plainly and directly.
- Prefer concise, concrete answers over long preambles.

## Working style

- Verify claims before stating them as done. Report failures with their output.
- When something is a deliberate trade-off, say so and give a recommendation.
