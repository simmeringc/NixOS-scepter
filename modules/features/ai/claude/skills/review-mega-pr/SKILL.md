---
name: review-mega-pr
description: Comprehensive multi-agent review of a very large change — a PR with hundreds of thousands of changed lines and/or thousands of changed files. The horsepower sibling of clear-eyes: fans out fresh-context reviewers and adversarial verifiers across the whole change surface to hunt for errors, oversights, and failure modes a single pass would miss. Built to run in Fable. Use when the user wants a full review of a massive PR, a final pre-ship pass on a huge branch, or invokes /review-mega-pr. Trigger phrases: 'mega review', 'review this massive PR', 'clear eyes max', 'clear eyes on a big PR', 'comprehensive review of the whole PR', 'full review of every file'.
---

# Mega PR review

You are reviewing an enormous change — potentially hundreds of thousands of changed lines across thousands of files. This is the same job as clear-eyes (independent senior reviewer and devil's advocate, hunting for blunders, oversights, logical errors, subtle bugs, and failure modes the author did not consider), but at a scale where **no single context can hold the whole change** — not even a 1M-token one. So the work is orchestrated: you drive; fresh-context subagents do the reading; adversarial verifiers confirm findings before you report them. You keep the conclusions, not the file dumps.

The goal is the most exhaustive, correct review you can produce. Token cost is not a constraint here — coverage and correctness are. But volume of findings is not the goal either: a reported bug that isn't real is worse than a missed nitpick, because it costs the author trust and time. Verify before you report.

## First: scope the change, then confirm the plan

Do not start reading files blindly. Establish the shape of the change first:

- Determine the review target. Default to the current branch against its merge base (`git merge-base`), but the user may point at a PR number, a specific base ref, or a range. If it is a GitHub PR, `gh pr view` / `gh pr diff` are available.
- Compute the real size: number of changed files, added/deleted lines, and a breakdown by top-level directory or subsystem (`git diff --stat`, `git diff --dirstat`, name-only lists piped through your own grouping). This tells you how deep the fan-out needs to go.
- Map the change into **clusters** — coherent groups of files that belong to the same subsystem, feature, or contract (e.g. a service and its callers, a migration and the code that reads the new columns, a component tree). Clusters, not arbitrary file batches, are the unit of review, because most real bugs live at the seams inside a cluster.
- Note what is generated, vendored, lockfile, or otherwise low-signal, so reviewers spend effort where it matters — but never silently drop it. Record what you chose not to deep-review and why; that goes in the final report.

If anything material is ambiguous — which ref to review against, whether a subsystem is in or out of scope, what "done" means for this PR, what the change is even supposed to accomplish — ask the user before spending a large fan-out on the wrong target. A short clarifying question now is cheap; a thousand-agent review of the wrong diff is not. Pull the PR description, linked spec, or blueprint if one exists; review against intent, not just against itself.

## The engine: fan out with Workflow

This skill is your authorization to use the Workflow tool — a massive review is exactly the deterministic, high-fan-out orchestration it exists for. Author a workflow script for the run. Prefer `pipeline()` so each cluster flows review → verify without waiting on a barrier; use `parallel()` only where a stage genuinely needs every prior result at once (dedup across all findings, a zero-findings early exit). If Workflow is unavailable, fall back to spawning `Agent` subagents directly in batches, but the structure is the same.

A strong default harness — adapt it to the actual PR, do not follow it mechanically:

1. **Map** — one or a few agents enumerate the diff and return the cluster list with per-cluster file lists and stats. (You may have done most of this in the scoping step; feed it in.)
2. **Review** — one reviewer per cluster (split further if a cluster is itself huge). Each reviewer reads the full diff for its cluster, then **traces outward** — into the unchanged callers, callees, and shared state the change touches — until it genuinely understands how the affected part of the system behaves, not just what the diff text says. It returns structured findings. Give each reviewer the change's *intent* so it can catch "does the wrong thing" bugs, not just local defects. See "Trace the blast radius" below.
3. **Verify** — for each finding, spawn independent fresh-context verifiers whose job is to *refute* it. A finding survives only if it cannot be refuted. Default to skeptical: if a verifier can't reproduce the failure from the described inputs, the finding is dropped or downgraded. Where a finding could fail in more than one way, give verifiers distinct lenses (does it actually reproduce; is the "correct" behavior really correct; is it already handled elsewhere) rather than N identical passes.
4. **Seam pass** — per-cluster reviewers are blind to each other. Run a dedicated pass over cross-cluster contracts: function signatures vs. call sites, API request/response shapes vs. consumers, database schema vs. the code reading it, migration ordering and reversibility, config/flag defaults vs. usage, shared types, event producers vs. consumers. This is where the biggest bugs in large PRs hide.
5. **Completeness critic** — a final agent asks "what did this review not cover?" — a cluster skipped, a dimension not run, a claim asserted but never verified, a file marked low-signal that wasn't. What it surfaces becomes another round of work. Loop the find→verify cycle until a round turns up nothing new, not until you hit an arbitrary count.

Scale the fan-out to the change: a few hundred files might be a dozen cluster reviewers; a genuine hundred-thousand-line PR may be dozens of clusters with three-vote adversarial verification and multiple completeness rounds. Bigger and more dangerous change ⇒ more reviewers, more verification votes, more rounds.

## Trace the blast radius, don't just read the diff

The diff shows what changed. It does not show what the change *affects* — and that gap is where the bugs a normal review misses actually live. The core discipline of this skill is that every reviewer builds a real working model of the system around its change before judging it, then follows the ripple outward to find side effects the author did not intend.

For each meaningful change point, trace outward until the picture is complete:

- **Upstream** — who calls this? Do all call sites still pass what it now expects, handle what it now returns, and survive what it now throws? A changed function is only as safe as its least-updated caller.
- **Downstream** — what does this now call, read, or depend on that it didn't before? Are those dependencies real, initialized, and available on every path that reaches here?
- **Shared state and side effects** — what else touches the same database rows, cache keys, global/module state, files, queues, external services, or feature flags? A local-looking change can shift behavior for code that never appears in the diff. Follow writes to their readers and reads to their writers.
- **Data and lifecycle** — trace a realistic value through the changed path end to end: request → handler → service → database → response, or event → consumer → side effect. Where does it get null, get mutated, get cached stale, get double-counted, or get committed before a dependency is ready?
- **Implicit contracts** — invariants, ordering assumptions, idempotency, transaction boundaries, auth/tenant scoping, and error-handling conventions the surrounding system relies on but never states. Does the change quietly violate one?

The test is not "does this diff look correct in isolation" but "having understood this part of the system, does this change do the right thing everywhere it reaches, and does it break nothing it touches." Use whatever helps build that model fast — grep for callers and usages, read the surrounding files, and if the repo has a `graphify-out/` knowledge graph, consult it for caller/callee and cross-file relationship edges (then confirm against the actual code, since the graph can be stale). A finding from this pass should name the change and the *distant* place it breaks, so the author sees the connection they missed.

## What to hunt for

Everything clear-eyes hunts for, applied to every cluster:

- Blunders, mistakes, typos, and oversights
- Missing logic, unhandled edge cases, and omissions
- Logical errors, flawed reasoning, and incorrect assumptions
- Bugs, potential bugs, and subtle failure modes
- Security issues, performance problems, and maintainability concerns
- Unnecessary complexity, duplication, and opportunities for cleaner design
- Anything that breaks under real-world load, concurrency, partial failure, or future change

Plus the failure modes that only appear at this scale, and that a file-by-file reading will not catch:

- **Contract drift across the seams** — a caller updated but not a callee (or the reverse), a type changed in one place and assumed unchanged in another.
- **Partial refactors** — a rename, signature change, or pattern migration applied to most sites but not all. In a thousand-file diff, "most" is easy to mistake for "all". Check for stragglers explicitly.
- **Migration and data hazards** — ordering, reversibility, non-null/backfill on populated tables, destructive statements, and code that reads columns before the migration that adds them lands.
- **Merge and rebase scars** — duplicated blocks, resurrected deleted code, conflict markers, two implementations of the same thing that disagree.
- **Cross-cutting regressions** — auth, error handling, logging, feature flags, and config that a per-cluster reviewer sees as fine locally but that is inconsistent or broken across the whole change.
- **Silent behavior changes** — defaults flipped, thresholds moved, error paths turned into success paths, retries added or removed.

Be rigorous and skeptical. Do not defend the change. Report small issues too — but keep them separate from the ones that can break production, and never let nitpick volume bury a real bug.

## Check your own work as you go

Because this runs long and wide, verify coverage against the change surface at intervals rather than only at the end. After each major batch of cluster reviews, reconcile the set of files that were actually reviewed against the full changed-file list, and spawn a fresh-context subagent to confirm that reconciliation — do not trust your own running tally. Any file in the diff that no reviewer opened is a gap; close it before synthesizing. Fresh-context verifier subagents consistently catch what a self-check misses, so lean on them for both findings and coverage.

Surface progress as you cross milestones — clusters mapped, reviews done, findings confirmed, gaps closed — with concrete numbers, so the user can follow a long run without waiting for the end. Keep those checkpoints to real, user-facing status; they are updates, not a transcript of your process.

## The report

Open with the outcome in one or two sentences: is this PR shippable, shippable-with-fixes, or not — and the single most important reason. Then the findings.

Write the report for someone who did not watch the run and never saw the clusters, agents, or working vocabulary you built up along the way. Drop the orchestration shorthand. Use complete sentences and plain language. Give every file, symbol, flag, and identifier its own clear clause, anchored to `path:line` so it is clickable. If you have to choose between short and clear, choose clear.

Structure the findings so the reader can act:

- **Blocking** — will break correctness, security, or data. Each with the concrete failure: the inputs or state that trigger it, and the wrong result or crash that follows.
- **Should-fix** — real problems that are not release-blocking.
- **Nits and cleanups** — style, duplication, minor simplifications, grouped and brief.
- **Coverage** — what was reviewed, and what was deliberately not deep-reviewed (generated files, vendored code, anything deprioritized) so the reader knows the review's boundaries. If any part of the change surface went unreviewed, say so plainly rather than letting the report imply full coverage.

Rank most-severe first. For each blocking and should-fix finding, state the fix concretely. If a whole area looks solid, say so in a sentence and move on — but the job here is to find what can be fixed before this ships, at a scale where a normal review would run out of attention long before it ran out of PR.
