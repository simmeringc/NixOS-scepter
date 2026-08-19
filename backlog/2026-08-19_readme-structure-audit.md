# 2026-08-19_readme-structure-audit.md: review of the README restructure

_Snapshot: 2026-08-19. Status: **audit complete; nothing here is applied** except one
paragraph fix that adding this file itself forced (F2, applied in the same commit as this
document). Subject: `README.md` after the day's restructure, the decoupled module comments,
and the prose conventions across `subsystems/` and `backlog/`. Findings are F-numbered,
recommendations R-numbered and ranked; each finding carries its exact location and proposed
fix so a later pass can execute without re-deriving anything._

_Amended later the same day, during execution of the dating decision: F2's applied fix was
superseded within hours by a rule change (everything under `subsystems/` and `backlog/` is
now dated, the style guide alone excepted), and F4's count of dangling section numbers was
six, not five; the sixth sat in the staged-rollout header and had scrolled past a truncated
grep. The renames that followed touched five files and every reference to them._

## Scope and method

Reviewed: the full README top to bottom as it stands after the restructure (named sections,
exhaustive checked tree, the record seated beside it, decoupled citations); the rewritten
comments in the ninety-odd files the decoupling touched; and the backlog and subsystem prose
for consistency with the new regime.

Run as evidence: the three tree checks; `git grep` sweeps for section citations in every
tracked file; the full system eval (`nixosConfigurations.nixos` evaluates); `statix`
(informational suggestions only, pre-existing) and `deadnix` (clean); the 120-character cap
scan; a path-existence check of every repo path named in prose; and a `my.*` option check of
every option named in prose against the evaluated config.

## Verified sound

Stated once, so the findings below read against a known-good baseline:

- No tracked file outside `README.md` cites a README section, by word or by number, in any
  form the sweeps could construct. The reorderability claim in the header is true today.
- All three tree checks pass, the tree matches the filesystem exactly at the level it
  shows, and every line is inside the 120-character cap.
- The reading order is coherent: identity, layout, mechanics, conventions, then operations.
  *The record* beside the tree answers the question the tree raises, where it raises it.
- The decoupled comments spot-checked across the four rewrite patterns read as self-standing
  claims. None of the sampled files needs the README open to understand its own header.
- The three-homes-for-prose rule holds everywhere it was tested, and the deleted per-
  directory index files are referenced nowhere.

## Findings

**F1. The record points the wrong way.** `README.md`, *The record*: "Modules get moved,
split and merged freely (see the rules of the tree below)". The rules sit above that
sentence since the restructure. Fix: "above".

**F2. The dated-files paragraph was false in both directions.** *File and folder
conventions* said everything under `subsystems/` is dated (the pairing and capture runbooks
and the style guide are deliberately undated) and that `backlog/` holds two dated lists (it
holds two dated and three undated files, and this audit makes a third dated one). **Applied
with this commit**, because adding this file would have widened the error: the paragraph now
states the global rule without enumerating, and enumeration was the failure.

**F3. The em-dash rule is contradicted by its own document.** *Conventions* says "No em
dashes in code, comments, or docs." The README carries em dashes on 17 lines; `modules/`
carries them on 44 lines across 21 files. The global writing rule this claims to mirror
says do not overuse them, which is weaker than a ban. Decide the rule, then make the text
and the practice agree: either soften the bullet to match the global rule, or keep the ban
and sweep the 61 lines. Do not sweep silently; the choice changes house style.

**F4. Five dangling section numbers survived in the recommendations backlog.**
`backlog/2026-06-21_recommendations.md` lines 199, 209, 214, 216 and 221 still say "§5",
"§5.2", "§4" and "§6.1" meaning README sections that no longer exist by number. They
survived every sweep because the word README is not on those lines. Fix: reword to section
names ("the illustrative enum in *Features declare options; hosts set them*", "the layout
tree", "the documentation rules"). The same file's "future-considerations.md §1" is that
document's own numbering and is correct.

**F5. A backlog item was superseded by the restructure and does not say so.** The same
file's section "Structural: slim the README layout tree" argues for removing the per-file
roster. The tree went the other way: exhaustive, with checks that keep it honest. Per that
file's own convention, strike the item in place and note what superseded it. The adjacent
item, adding `"niri"` to the illustrative desktop enum, is still valid and still open.

**F6. One elliptical sentence.** *Why this paradigm*, point 4: "declarative storage (disko)
is staged and has not (`backlog/staged-rollout.md`)". "Has not" lost its verb in an edit.
Fix: "has not landed".

**F7. Two awkward name-references.** *Home Manager integration* ends "See the convention in
*Conventions*", a self-noun that reads as a stutter; and mid-sentence
"(`osConfig.my.roles.graphical`, *Profiles, roles, and hosts*)" drops a section name as
apposition where "(see *Profiles, roles, and hosts*)" is meant. Both are wording, not
correctness.

**F8. Markdown italics inside a bash fence.** *Everyday commands* has
`(*Home Manager integration*)` inside the code block, where asterisks render literally. A
command comment should carry plain words or nothing.

**F9. History narrative in the header.** "…was not true until the numbers came out of 168
comments across the repo" is the kind of past-state sentence the repo removes elsewhere.
The parallel narrative inside documentation rule 6 is the argument for the rule and earns
its place; the header clause is optional and can end at "reordered freely".

**F10. Ragged wrapping.** Ten prose lines sit at 109 to 120 characters beside 75-character
neighbours, produced by mechanically substituting long section names into lines wrapped for
short numbers. Inside the cap, purely cosmetic, worth one rewrap pass.

**F11. Fifty section-number citations remain in `modules/`, aimed at subsystem documents.**
Roughly forty cite `app-design/quickshell/style-guide.md §N`; the rest cite results docs,
design docs, plans and runbooks. The dated records are append-only, so their numbers are
stable and citing them is sound. The style guide is undated and maintained, which makes its
`§N` exactly as fragile as the README's were. Decide one policy: name its sections the same
way, or declare in its header that its section numbers are frozen identifiers.

**F12. Nothing enforces any of the invariants.** The three tree checks, the no-section-
citations rule, and the 120-character cap exist as prose and as discipline. Every list that
drifted this week drifted because nothing ran a check. The pre-commit hook already gates
secrets; the same hook can run the three `diff`s and two `grep`s in well under a second.

## Directional review

The day's structural decisions, each with a verdict:

- **Sections by name, nothing external citing them.** Correct, and the precondition for
  every future restructure. It stays true by discipline alone until F12 lands.
- **The exhaustive checked tree as the one index.** Correct. The earlier truncated tree
  and the deleted per-directory indexes both failed the same way; the check is what makes
  exhaustive safe. Fragile without F12.
- **The record beside the tree; This machine beside the commands.** Correct; each answers
  its question where the reader asks it.
- **Build order in `backlog/staged-rollout.md`.** Correct home. The file mixes landed
  steps with unstarted ones, which matches the strike-in-place convention the backlog
  already uses; no change needed.
- **Decoupled comments.** Correct trade. The residual risk is paraphrase drift, and it is
  smaller than the pointer drift it replaced: a paraphrase describes the file it sits in,
  which its editor can see, where a pointer described a heading nobody was checking.

## Recommendations, ranked

- **R1. Enforce the invariants in `.githooks/pre-commit`** (F12): the three tree diffs, a
  grep proving no file outside `README.md` cites a README section, and the line-length cap.
  This converts the week's lessons from discipline into mechanism, and it is the only
  recommendation that keeps the rest true without anyone remembering to.
- **R2. Apply the small correctness batch**: F1, F4, F6, F7, F8, and strike the superseded
  item (F5). One commit, no decisions required.
- **R3. Decide the em-dash rule** (F3) and make text and practice agree.
- **R4. Decide the style-guide citation policy** (F11).
- **R5. One cosmetic rewrap pass** (F9, F10) when the file is next open anyway.
