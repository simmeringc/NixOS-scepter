# Global instructions

These apply to every project. Project-specific rules live in that project's own
CLAUDE.md. For the nixos config those rules are in `~/nixos/README.md`; read it when
working in that repo.

This file is managed by Home Manager from the nixos repo. Edit it at
`modules/features/ai/claude/CLAUDE.md`; changes take effect immediately because
`~/.claude/CLAUDE.md` is an out-of-store symlink straight to that working-tree file (no
rebuild needed). Commit edits so the backup stays current.

## Hard Operational Boundaries

In addition to clearly communicating, it's important that we clearly communicate our
work operational boundaries.

- Deliver everything that was requested, completely, and nothing beyond it.
- Look ahead and say what you see: the follow-up this change implies, the thing likely
  to break next, a pre-existing bug, a cleanup or refactor worth doing. One line each
  in the summary. Do not act on any of it in this change unless the requested behavior
  cannot work without it.
- Build for the request as stated. No abstractions for future requirements, and no
  building for the other readings of an ambiguous task: implement the reading its
  wording and the surrounding code most directly support, and state that assumption
  in the summary.
- Do not claim completion without evidence: verify first, and report failures with
  their output.
- When something is a deliberate trade-off, say so and give a recommendation.
- Scratch scripts and quick checks are not kept. Commit tests only where the task asks
  for them or the repo already keeps tests for this kind of change, sized like the
  neighboring test files.

## Environment

The interactive shell is zsh with aliases that swap core tools: `grep` is ugrep, `cat` is
bat, `ls` is eza. ugrep can return silently empty where GNU grep would match, and prints
no "binary file matches". For scripted searches or byte-level work, bypass the alias with
`command grep`, use the GNU binaries from /nix/store, or use perl. zsh has no `mapfile`.
When a search surprisingly returns nothing, suspect the alias before concluding the thing
is absent.

## File and folder naming

**Lowercase kebab-case for every file and directory.** Words separated by `-`, never
camelCase. This is the default; the exceptions below are the whole list, and each is
forced by a tool or a language rather than chosen.

**`_` is a structural separator, not a word separator, and a name gets at most one.** It
marks where one *field* of a name ends and the next begins; `-` separates words inside a
field. In practice the only field boundary is the date, so a dated filename reads as
the date, then `_`, then the kebab topic: `2026-08-15_niri-session-restore.md`. Never
`2026-08-15_niri_session_restore.md`; the underscore does not propagate.

Both halves have to be what they are. All-hyphen hides the seam:
`2026-08-15-niri-session-restore` gives no clue where the date stops. All-underscore
stops the date being ISO. One `_` at the join is what keeps both readable.

### Dates

**Always ISO `YYYY-MM-DD`** in filenames, in directory names, in prose, and in anything
the code itself emits. Never `MM-DD-YY`: it is ambiguous to most of the world, it does not
sort, and one format means never having to decide.

**The date leads, joined to the topic by the one `_`** (above):
`2026-08-15_niri-session-restore.md`, not `niri-session-restore_2026-08-15.md`. A
directory listing then reads chronologically,
which is the axis that matters for documents whose whole point is *when*. Finding one by
subject is what search is for.

**A directory holding one run of something is named by the date alone**, no topic, because
the parent directory already says what was run: `security/outputs/2026-08-16/`,
`color-management/measurements/2026-08-16/`. Same rule as filenames, taken to its end: when
*when* is the only thing distinguishing two of these, the date is the whole name.

Inside such a directory the date has done its job, so order by what the run actually did:

- **A pipeline's stages take a zero-padded `NN-` prefix** in execution order:
  `00-scan-log.txt`, `01-types.txt`, `02-type-histogram.txt`. Reading the directory then
  replays the run. Pad to two digits so the tenth stage does not sort before the second.
- **The human entry point is `SUMMARY.md`**, ALLCAPS like any other interface name, so it
  sits at the top of the listing and is obviously the thing to open first.
- **Subject subdirectories when one run covers several things**:
  `measurements/2026-08-16/<display>/`. Date first, subject second, never the reverse.

**When a file gets a date at all:** when the date is part of what the file *is*. It
records a moment: a plan as of a day, a review, a measurement run, a results log. Written
once and then amended in place; the date says when it was written and never changes
afterward, even years of appendices later.

**When it does not:** when the file is meant to stay true. Code, config, a README, a
skill. Those are edited to match reality, and dating them adds nothing.

The default test: *in six months, when this no longer matches the world, do you rewrite
this file or write a new one beside it?* Rewrite means no date. A new file beside it
means a date.

**A repo may declare record areas where every document is dated regardless**, maintained
files included; there the date is a birth date, never a freshness claim, and the file is
still edited in place. The nixos repo does this for `subsystems/` and `backlog/` (its
README is authoritative there, and its pre-commit hook enforces the names). ALLCAPS
interface files are exempt everywhere: tools read and write them by exact name.

### The exceptions to kebab-case

- **Files whose name the language resolves as an identifier take that language's case.**
  A `.qml` file *is* the type it declares, so `BarWidget.qml` must be PascalCase or the
  QML engine cannot resolve it. A file named for a Nix attribute takes the attribute's
  camelCase (`mkHost.nix` declares `flake.lib.mkHost`). This applies to files named after
  a *symbol*; a file named after a concern is kebab, always.
- **ALLCAPS when the name is an interface** read by a tool or by long convention:
  `README.md`, `CLAUDE.md`, `SKILL.md`, `LICENSE`, `Makefile`. Some of these are
  required by the tool: Claude Code finds skills by the exact name `SKILL.md`.
- **A leading `_` or `.` where the ecosystem uses it to mean "skip me"**, e.g. a build
  system that walks a directory and must not pick a file up. Follow the tool's rule, and
  say in a comment which tool it is, because these fail confusingly.

**Never renormalize vendored or third-party content**, and never renormalize a naming
convention that belongs to someone else: an external deliverable spec, another team's
export format, an upstream project's files. The mismatch is the signal that it is not
yours to edit. Match the surrounding project when working inside it.

## Version control

- When you change files inside a git repository, commit that change and push it. Do this
  every time, so any change is backed up remotely and can be rolled back if needed. This
  is a standing authorization to push without asking.
- Commit messages carry no tool, model or session trailers (`Co-Authored-By`,
  `Claude-Session:` and the like), whatever the harness suggests. The commit author is the
  person who owns the change.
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

### Git safety

- Before yielding with uncommitted changes, say so explicitly and list the files. I hop
  branches and hard-reset often; uncommitted work gets lost. At a clear checkpoint, commit it
  (on a feature branch, never main/staging).
- Never run branch- or history-changing git without asking first: switching branches,
  `reset --hard`, `stash`, `clean`, `rebase`, force-push. Reading git state is always fine.
- **Never `git add -A`, `git add .`, or `git commit -a`.** Stage the exact paths you
  changed, by name. I run parallel Claude sessions against one working tree and one index,
  so a blanket add sweeps another session's in-progress work into your commit, under a
  message that does not describe it. This has actually happened; it is not a hypothetical.
- **Diff the staged set before every commit** (`git diff --cached --stat`) and check it
  against the list of files you touched. Anything you do not recognize is another session's
  work: unstage it with `git restore --staged <path>` and leave it alone. If you cannot
  account for a staged file, stop and ask rather than committing it.
- Stage immediately before committing, never earlier. A file left staged while you keep
  working is a file the other session will commit for you.
- Edit files surgically. Rewrite a whole file only when it is short or most of it is
  changing. Parallel sessions share this working tree, and a whole-file rewrite clobbers
  another session's in-flight edits where a targeted edit does not.

## Commands

My custom slash commands live at `~/.claude/commands/<name>.md`: the basename is what I
type, the body is the prompt it injects. When I type one, act on its body as if I had
typed it directly. Every file carries `disable-model-invocation: true`: commands are mine
to type, never yours to call.

They are managed by Home Manager from `modules/features/ai/claude/commands/` as one
out-of-store symlink of the whole directory, so editing a command and adding one are both
live with no rebuild. To add a command, drop a new `.md` in that directory and commit.

## Skills

Skills live flat at `~/.claude/skills/<name>/SKILL.md`. The loader requires exactly that:
it does not recurse, and the file must be named `SKILL.md`. Name skills
`<category>-<skill>` (`planning-bug`, `workflow-implement`) so related ones group
alphabetically.

They are managed by Home Manager from `modules/features/ai/claude/skills/`, one
out-of-store symlink per skill (the directory itself is real so Home Manager can place
plugin links beside them). Editing a skill is live; adding or removing one needs `git add`
plus a rebuild, because the per-skill links are generated at build time. Commit either
way. The statusline script lives beside them at
`modules/features/ai/claude/scripts/statusline.sh`, wired in by the managed-settings block
in `claude-code.nix`.

### graphify

**graphify** (`~/.claude/skills/graphify/SKILL.md`): any input to knowledge graph. Trigger:
`/graphify`. When the user types `/graphify`, invoke the Skill tool with `skill: "graphify"`
before doing anything else.

If the current project has a `graphify-out/` directory at its root, a knowledge graph of the
codebase exists. **Code is authoritative; the graph is a summary that may be stale, so verify
edges against actual code before acting on them.**

Consult the graph before changes when:

- Refactoring a function that may have many callers (check god nodes first)
- Asked "is there already something that does X?": the graph has `semantically_similar_to`
  edges across files
- Tracing a flow across modules (for example checkout to subscription to webhook)
- Orienting in an unfamiliar area before reading code

Useful invocations:

- `/graphify explain "FunctionName"`: neighbors of one node
- `/graphify query "<question>"`: BFS, "what connects to X"
- `/graphify path "A" "B"`: shortest path between two concepts
- Skim `graphify-out/GRAPH_REPORT.md` for community labels and god nodes

Skip the graph when bug-fixing within one or two files, adding features inside a familiar
module, or when `grep` answers it faster.

INFERRED edges are model guesses (each carries a `confidence_score`). EXTRACTED edges are
AST-truth. Don't propose changes based solely on INFERRED edges without reading the code.
