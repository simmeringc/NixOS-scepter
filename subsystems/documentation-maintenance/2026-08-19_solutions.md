# 2026-08-19_solutions.md: what was built so the prose stays true

_Snapshot: 2026-08-19. Status: **everything below is implemented and pushed**, except the
two items in "Deliberately not done", which are decisions rather than omissions. Companion
to `2026-08-19_findings.md`: that file says what was wrong and why it mattered, this one
says what now exists instead, so a reader who wants the state of the system reads this and
a reader who wants the evidence reads that. F- and R-numbers refer to the findings file._

## The shape of the system now

**S1. Sections are named, and only the README knows its own names.** Every heading is a
name, every internal reference uses the name, and no file outside `README.md` references a
section of it at all, in any spelling. This is what makes the document reorderable, and it
is enforced, not promised (S7).

**S2. Claims live inline; pointers name files, never places inside them.** The 168
README-section citations are gone from 91 files, each replaced by the claim it was standing
in for ("app-managed state, left to the app", "cross-layer, a NixOS module and a Home
Manager module in one file"). The same policy then executed against the fifty-odd
coordinates aimed at the style guide, the plans and the runbooks (F11, R4). The reasoning,
argued in full in the findings file: file pointers fail loudly and follow renames
mechanically, section coordinates fail silently, and dated does not mean frozen.

**S3. The layout tree is the one index, exhaustive and checked.** Every feature folder,
subsystem and backlog file has a line; three `diff`s in the README prove the tree matches
the filesystem; a new entry lands in the same commit as its line. The per-directory index
files are deleted and stay deleted.

**S4. Each explanation sits where its question arises.** The record directories are defined
directly under the tree that lists them; the machine table sits beside the commands run on
it; the staged build order lives in `backlog/2026-08-19_staged-rollout.md` with the README
holding only the never-enable-speculatively rule.

**S5. Everything under `subsystems/` and `backlog/` is dated** by first writing, never
rewritten, the style guide alone excepted; five files were renamed to comply and every
reference followed. Interface names (`README.md`, `SUMMARY.md`, `NOTES.md` in a dated run
directory) stay undated.

**S6. Module comments carry constraints, not chronicles.** The 121 lines of dated
narrative are rewritten as present-tense rules: the second-dictation-daemon design is
rejected rather than remembered, the Backrest removals read as what the click deliberately
does not do, the vkms-era notes state what a parking output must satisfy. Kept on purpose:
measurement provenance (strace counts, meter sessions, a quoted journald incident), version
pins, and example strings, because a date that says how stale a number might be is data.
Two stale key names surfaced during the rewrite and were corrected against the live config
(the watcher triggers are middle mouse and Alt+Grave).

**S7. The invariants are mechanism, not discipline.** `.githooks/pre-commit` gates every
commit: the three tree diffs, the no-README-citation grep in both spellings, the
no-coordinate grep over `modules/`, and the README's 120-character cap, all before the
existing gitleaks scan. The hook blocked its own first commit, catching a coordinate that
survived in a file whose staged deletion had hidden it from every worktree sweep; gating
the index rather than the diff is why it caught what the sweeps could not.

**S8. Status blocks are the one copy of status, and they were made true.** The sunshine
design record's header said unproven while its own amendments recorded the stream
verified; it now leads with the verified state and tells the reader the amendments
supersede the paragraphs above them. The display-manager record gained the status block it
never had. No index anywhere carries a status.

**S9. Style rules match practice.** The em-dash ban, contradicted 61 times by its own
repository, is softened to the global do-not-overuse rule it always claimed to mirror
(F3, R3). The superseded slim-the-tree backlog item is struck with a note naming what
superseded it.

## Deliberately not done

- **The srgb-clamp patch keeps its two section coordinates.** They sit inside patched niri
  source, so editing a comment there costs a full niri rebuild; the pre-commit gate
  exempts that one file by name. Take them out whenever the patch is next rebuilt for a
  real reason.
- **F16's status-touch hook** (a commit touching a dated record must touch its header) is
  recorded as an idea and not built: it would fire on every appendix edit and teach people
  to make noop header edits, which is worse than the drift it prevents. The audit habit
  plus S8 is the working answer.

## What keeps this true

The hook (S7) holds the mechanical invariants. What it cannot hold, prose meaning what it
says, is held by the audit habit this subsystem records: read the documents as a stranger,
check their claims against the filesystem and the evaluated config, and write the findings
down before fixing anything. The findings file is the worked example.
