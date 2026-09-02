---
name: workflow-blueprint-implement
description: Execute a complex solution blueprint (T###-style main doc + ST## subtask specs) end to end with engineering agency; dependency-ordered subtasks, spec-vs-code verification before every edit, learn-as-you-work improvements implemented and reported as blueprint deviations, per-subtask review loops to convergence, and PR/CodeRabbit discipline. Use when the user says "implement the blueprint", "execute T0##", "start building the <name> blueprint", or points at a system/specs/blueprints/T###/ directory and asks to build it. For simple single-doc plans use workflow-implement instead.
---

# Implementing a Complex Blueprint

The blueprint is a reviewed hypothesis, not ground truth: and you are an engineer, not
a transcriber. Verify its citations against current code before acting on them. As the
code teaches you things the authors couldn't see, exercise judgment: **a genuinely
better approach for the same deliverable gets built, the spec gets amended to match,
and every deviation is reported at the end.** Don't ask mid-flight for reversible
improvements; don't silently build the worse thing because it was written down.

## Orient (before any code)

1. **Read everything**: main doc, every subtask, and the Final Considerations / audit
   subtask (ST08-style); it records the landmines and dispositions. Required reading.
2. **Execution order** from dependency + collision notes: explicit orderings win;
   "land early" removals go first (never thread a doomed flag/prop through new code);
   shared-file subtasks land sequentially in specced order; typical shape is
   schema to hardening to services to UI.
3. **Spot-verify load-bearing citations** (signatures, DDL, middleware order) against
   current code: delegate to Explore agents; bounded: when you have enough to act,
   act; don't re-litigate decisions the blueprint records as made. Drift: amend the
   spec first, own commit, audit-doc note.
4. **Coverage ledger**: completeness lives here, not in memory. Commit
   `T###-execution-ledger.md` beside the specs as the run's first commit, **one
   section per subtask** (sequential commits then touch disjoint hunks). Rows: every
   Deliverable bullet, Implementation step, and Verification bullet, **plus one row
   per cross-cutting canon rule per subtask** (design/mobile/interaction-states;
   they appear in no subtask's own checklist and are the most-missed class), plus
   rollout/ops notes and RESOLVED Open Questions; deferred OQs get no rows. Statuses:
   `pending / built / verified / deviated (note) / deferred (why)`. Delegate the
   extraction (it's mechanical). Also TaskCreate one task per subtask.

## Git & environment

- **Precondition: you're already on a worktree branched off the target branch.**
  The whole feature is built here. Verify the base is the target branch at its
  **fetched origin tip** (tooling defaults have silently based work on origin/main);
  if it isn't, stop and fix that before writing any code.
- **The target branch receives exactly ONE PR for the whole feature.** Subtasks are
  sequential commits on this one branch: never separate branches, never a PR per
  subtask. Branch name is the feature's, not the subtask's.
- **Work the subtasks sequentially and carefully**, in dependency order. Parallelism
  is welcome *only when it's lossless*: it must never reduce implementation quality.
  Safe parallelism lives inside a subtask: read-only agents need no checkout,
  mechanical delegates share the branch, QA drives while you review. Never run two
  dev servers (documented local-corruption trigger); never run parallel CLI
  migrations (they collide on timestamps).
- **Baseline green before the first edit**, against the gates the repo *actually
  runs* (discover from CI/PR checks; tests only where a suite exists): app boots,
  gates pass, migrations apply on the base SHA. Record it: it's the control group.
- **First subtask = pipeline shakedown**: fix loop friction there before scaling
  into delegation.
- **Plain merges only: no rebase/force-push without explicit user sign-off.**
- **Merging is user-gated** (unless durably authorized): you drive the single PR to
  the handoff bar and surface it; the user gives the merge word.
- **Absolute paths / `git -C` for every git op**; verify `git branch --show-current`
  before every commit (a persisted `cd` has misdirected commits before).
- **The subtask is the commit unit**: commit at each subtask's done bar (loop
  step 7); within a long subtask, checkpoint-commit anything you'd hate to lose (a
  branch-hopping repo eats uncommitted work). Two commits stand apart: the coverage
  ledger is the run's first commit, and each spec amendment rides its own commit (or
  the code commit that forced it).
- **Commit messages carry the feature's story**: Conventional Commits
  (`type(scope): subject`, repo convention); subject names what changed and its
  `ST##`. `git log` should read as the changelog: the `release-pr` composer clusters
  commits into named streams and drops cosmetic ones, so keep "wip" / "retrigger
  Vercel" noise out of the feature's history.
- **Migrations only via `supabase migration new`** (or repo equivalent); re-date
  against a moved head; never hand-write timestamps or hardcode per-env UUIDs.
  **Validate DB work on the local stack only** (`supabase db reset` proves ordering
  + idempotency); remote environments receive migrations exclusively through the
  merge pipeline: never by hand, regardless of reachable credentials.

## Per-subtask loop

1. **Re-read the subtask fresh** plus Collision Risks and Pattern References; open
   the referenced canon files and match their idiom: don't invent a parallel one.
2. **Run the spec's embedded introspections literally** (constraint names,
   `rolconfig`, FK names). A skipped introspection is a silent no-op migration or a
   wrong-name DROP waiting in prod.
3. **Build only what the spec requires**: no embellishment, speculative error
   handling, or premature abstraction; validate at system boundaries only. (A better
   way to the *same goal* is step 5, and encouraged.) Delegate mechanical edits with
   the why + spec excerpt, lower effort is fine there; keep schema/security/semantics
   in the main loop; continue long-lived subagents via SendMessage instead of
   re-briefing; don't block on the slowest.
4. **The Verification section is the acceptance contract.** Run every bullet
   literally, including the adversarial ones (permission-denied probe, the timeout
   that must actually fire, byte-identical diff, non-zero RLS values), and drive
   the real flow (/verify or the repo's QA agent). Typecheck proves nothing about
   behavior.
5. **Spec conflicts: decide and act.** *Drift* (spec cites what no longer exists):
   reconcile, same PR, audit note. *Improvement* (same deliverable; at least equal
   on every binding Constraint: security only tightens, canon compliance, backward
   compat; a two-sentence why): build it, amend the spec to describe what you built,
   record the deviation, and update any later subtask spec the discovery
   invalidates. Never let spec and code diverge silently. Better = simpler, more
   reused, more canonical: not more.
6. **Review to convergence before you commit the subtask**: fresh-context checker
   subagents verifying the diff against the subtask spec (they outperform
   self-critique); on long subtasks, check at intervals, not only at the end; repeat
   until a pass is dry; extra passes on security- or money-adjacent code; don't
   manufacture findings. UI subtasks capture driven evidence for the PR (QA
   screenshots, desktop + 375px).
7. **Subtask done bar, then commit and move on**: all the subtask's ledger rows
   `verified` or explicitly `deviated`/`deferred`; repo gates green; the work
   committed on the feature branch. No PR yet: subtasks accumulate on the one branch.
   Update the ledger as you go; an unticked row is a visible decision, never an
   oversight.

## Ship: one PR for the whole feature

Once every subtask has cleared its done bar:

1. **Open the single PR** from the feature branch to the target branch: it
   encapsulates the whole feature, subtasks and all. This PR is a **child of the
   eventual staging-to-main release PR**, so write the body as clean input to the
   `release-pr` composer, which harvests these fields per child PR. Title carries the
   **T### tag** + feature name (that's how the release groups it by initiative). Body
   is dense and declarative (lead each bullet with a noun or verb, never "this PR
   adds") in this order:
   - **Deviations from the blueprint** first: spec said X, built Y, two-sentence why
     (an empty list is a valid, explicit result).
   - **What shipped**: 3–8 distilled bullets across the subtasks/streams.
   - **Migrations**: basenames (strip the timestamp in narrative).
   - **Manual ops post-merge**: `- [ ]` checkboxes for anything that won't run on
     deploy (env vars, flag flips, prod-only seeds, third-party config): the rollout
     notes from cross-subtask integrity.
   - **Test plan**: `- [ ]` checkboxes grouped by feature (the driven verification
     bullets), plus the driven UI evidence from step 6.
   - **⚠️** on known limitations, follow-ups, or reverts.
2. **Run the bot-review loop autonomously: engineering work, not a handoff.**
   Disposition every finding: fix-and-push, or rebut with quantified rationale;
   record dispositions in the audit doc. Pushes dismiss approvals: repeat fix, then
   push, then re-watch until the bot approves with nothing new (or every remaining
   finding carries a rebuttal). Don't summon the user mid-loop.
3. **Handoff bar: "done, ready for your review"**: full ledger disposed (every row
   `verified`/`deviated`/`deferred`), repo gates green, the one PR pushed,
   bot-converged, and mergeable. Only then surface it: the user checks the work
   there and gives the merge word.

## Cross-subtask integrity

- After each subtask, re-check the collision files the next subtask cites: lines
  move.
- **Multi-day runs re-sync from the target branch** into the feature branch (plain
  forward-merge, per repo convention), re-run the baseline gates, re-verify
  citations the sync touched, re-date migrations.
- **Final completeness sweep, looped until dry**: fresh-context agents re-read the
  entire blueprint cold against the shipped code, hunting unimplemented
  requirements, unapplied cross-cutting canon, skipped ops steps, and ledger rows
  claiming `verified` that the code doesn't show. Fix or explicitly defer each;
  re-sweep. Completeness = a dry sweep + a fully-disposed ledger, never
  recollection.
- **Rollout notes become checklist items** (env vars, per-env cleanups,
  preview-branch verification): the most-dropped steps after code merges.
- **The final report is the PR body** (see Ship): it leads with deviations.

## Discipline

- **Three stop conditions per subtask** (success: the subtask's done bar; failure: two
  consecutive failed attempts at the same bullet, then stop, re-reconcile spec vs code,
  surface the conflict; budget: a subtask ballooning far past its scoped size means
  the spec or order is wrong) say so, don't grind.
- **Ground every claim in a tool result from this session**; report failures with
  their output; unverified means saying "unverified."
- **Never end a turn on a promise.** Pause only for destructive actions, real scope
  changes, or user-only input. **Blocked ≠ idle**: park the thread, state the ask
  once, keep working non-blocked subtasks, batch asks into the next report.
- **Write lessons to memory as they happen** (one per note, with the why).
- **UX/state specs**: server guarantees over client courtesy; degrade to the nearest
  useful artifact; never a silent failure; these outrank pixel-matching the mock.
- **Keep this skill lean**: prune whatever a real run proves unnecessary.

## When NOT to use

- Single-document plan or bounded fix to `workflow-implement`, or just do it.
- Authoring/reviewing a blueprint to `clear-eyes`.
- Specs declared frozen with no code access: this skill assumes you can and must
  reconcile spec against code.
