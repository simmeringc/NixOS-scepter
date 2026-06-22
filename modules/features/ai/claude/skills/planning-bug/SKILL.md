---
name: planning-bug
description: Plan a bug fix systematically — root cause analysis, reproduction steps, fix approach, and test plan. Use when the user describes a bug to be investigated and fixed, especially when the cause is non-obvious or the fix touches multiple files.
user-invocable: true
---

# Bug Planning

Create a new plan to resolve the `Bug` using the exact specified markdown `Plan Format`. Follow the `Instructions` to create the plan use the `Relevant Files` to focus on the right files.

## Instructions

- IMPORTANT: You're writing a plan to resolve a bug based on the `Bug` that will add value to the application.
- IMPORTANT: The `Bug` describes the bug that will be resolved but remember we're not resolving the bug, we're creating the plan that will be used to resolve the bug based on the `Plan Format` below.
- You're writing a plan to resolve a bug, it should be thorough and precise so we fix the root cause and prevent regressions.
- Determine the next global spec number by checking existing files across `system/specs/features/` and `system/specs/bugs/`. The first spec is `001`, then `002`, etc. Numbers are shared across features and bugs to form a single linear timeline.
- Create the plan in the `system/specs/bugs/` directory with filename: `{NNN}-{description}.md`
  - `{NNN}` is the zero-padded global spec number (001, 002, 003, etc.)
  - `{description}` is a short kebab-case name based on the bug (e.g., "fix-login-error", "resolve-timeout", "patch-memory-leak").
- Get the actual timestamp for the Metadata block by running: `date -u +"%Y-%m-%dT%H.%M.%S"`
- Use the plan format below to create the plan.
- Research the codebase to understand the bug, reproduce it, and put together a plan to fix it.
- IMPORTANT: Replace every <placeholder> in the `Plan Format` with the requested value. Add as much detail as needed to fix the bug.
- Use your reasoning model: THINK HARD about the bug, its root cause, and the steps to fix it properly.
- IMPORTANT: Be surgical with your bug fix, solve the bug at hand and don't fall off track.
- IMPORTANT: We want the minimal number of changes that will fix and address the bug.
- Start your research by reading the `README.md` file.

## Plan Format

```md
# Bug: <bug name>

## Metadata
- timestamp: `{timestamp}`
- spec_type: `bug`
- spec_number: `{NNN}`
- description: `{description}`

## Bug Description
<describe the bug in detail, including symptoms and expected vs actual behavior>

## Problem Statement
<clearly define the specific problem that needs to be solved>

## Solution Statement
<describe the proposed solution approach to fix the bug>

## Steps to Reproduce
<list exact steps to reproduce the bug>

## Root Cause Analysis
<analyze and explain the root cause of the bug>

## Relevant Files
Use these files to fix the bug:

<find and list the files that are relevant to the bug describe why they are relevant in bullet points. If there are new files that need to be created to fix the bug, list them in an h3 'New Files' section.>

## Step by Step Tasks
IMPORTANT: Execute every step in order, top to bottom.

<list step by step tasks as h3 headers plus bullet points. use as many h3 headers as needed to fix the bug. Order matters, start with the foundational shared changes required to fix the bug then move on to the specific changes required to fix the bug. Include tests that will validate the bug is fixed with zero regressions.>

## Notes
<optionally list any additional notes or context that are relevant to the bug that will be helpful to the developer>
```

## Bug

$ARGUMENTS

## Report

- IMPORTANT: Return exclusively the path to the plan file created and nothing else.