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

## Second pass, same day: every file's prose and comments

The first pass reviewed the README and the restructure. This pass swept every tracked file:
headers, option descriptions, history language, citation targets, status blocks, and the
grammatical integrity of all 198 lines the decoupling rewrote.

### Verified sound, second pass

- Every module under `modules/` opens with a header comment; every `.qml`, `.sh` and `.py`
  carries one (the Python files as docstrings, which an earlier grep here miscounted).
- Every `mkOption` in the repo has a `description`.
- No TODO/FIXME markers outside vendored content (`dev/shell/p10k.zsh`, exempt by the
  vendoring rule).
- All 198 lines changed by the decoupling read as complete sentences in context; the three
  raggedly wrapped ones are rewrapped with this commit.
- Every subsystem document carries a leading date, a status block, or both, after the two
  fixes below; run artifacts (`NOTES.md`, `SUMMARY.md`) are interface names and exempt.

### Findings, continued

**F13. History narrative in module comments, at scale.** 121 comment lines across roughly
forty files carry dated narrative or was/used-to language, against the documentation rule
that history lives in git and in the records. The concentration: `desktop/niri/config.kdl`
(18), `niri-desktops/plugin/Main.qml` (14), `modules/hosts/nixos.nix` (8),
`ai/voxtype/voxtype.nix` (7, including a paragraph on a daemon that no longer exists).
**Do not strip these mechanically.** Most encode landmine context that must survive; the fix
is a per-area pass that rewrites each as a present-tense constraint and moves the story into
the owning subsystem record, niri and voxtype first.

**F14. A stale status block, which is the failure the status rule exists to prevent.**
`2026-08-17_sunshine-design.md` opened with "built and running, unproven end to end... not
on a tailnet yet" while its own later amendments record the tailnet joined and the stream
verified. The one authoritative copy of status was wrong in the direction that causes bad
decisions. **Fixed with this commit**; the deeper lesson feeds F16.

**F15. A design record with no status block at all.**
`2026-08-18_display-manager-design.md`. **Fixed with this commit** with the minimal true
statement (built; per-feature truth recorded in its sections).

**F16. Status blocks are themselves unchecked.** F14 happened because amending a document's
body does not force its header. Candidate mechanism for the R1 hook, cheap version: a
commit that touches a dated subsystem document must also touch its first ten lines, or say
why not. Recorded as an idea, not a requirement; it may prove too noisy.

### The citation question, resolved as a recommendation

Asked directly: should the removed citations come back in a better form, and what should
happen to the fifty coordinate citations still aimed at subsystem documents (F11)?

**No restorations, and the coordinates should go there too.** The rule that earns its keep:
**state the claim inline; point at files when the full story lives elsewhere; never point
into a file.** Three reasons, all from this repo's own evidence this week:

1. **File pointers fail loudly and are checkable.** The dating renames moved five files and
   every pointer followed in one mechanical pass, because a dangling path is findable by
   grep and by the path-existence check. A dangling section coordinate is findable by
   nothing: it keeps resolving to *some* section, silently wrong.
2. **Dated is not frozen.** A dated record pins when work started, not its contents; the
   results docs amend themselves for weeks. So "cite only dated docs by section" is not a
   safe carve-out, and no carve-out means one uniform rule, which is the only kind that
   survives contact with ninety files.
3. **The claim was always the payload.** "No opening brace above the pragma" teaches the
   rule; the trailing "§12" taught only where to get lost when the guide reorders.
   Self-references within one document stay fine; a file is edited as a unit.

Adaptability over citation is the right instinct, priced honestly: inline claims can drift
from the rule they restate, and the mitigations are the periodic audit (this document) and
the R1 checks. That trade was already won once this week; the fifty remaining coordinates
are the same trade not yet taken. Executing F11 on this policy is one mechanical pass of
the same shape as the README decoupling, offered but not run here.
