---
name: workflow-implement
description: Implement a plan, blueprint, or specification document. Reads the plan, follows it phase by phase, marks tasks complete as it proceeds. Use when the user provides a plan/spec/blueprint and asks to execute the implementation.
user-invocable: true
---

# Implement the following plan
Follow the `Instructions` to implement the `Plan` then `Report` the completed work.

## Instructions
- Read the plan, think hard about the plan and implement the plan.

## Plan
$ARGUMENTS

## Report
- Summarize the work you've just done in a concise bullet point list.
- Report the files and total lines changed with `git diff --stat`
- After reporting, update the spec history log:
  1. Read the spec file's Metadata block to extract `spec_type`, `description`, and `prefix` (for blueprints) or `spec_number` (for features/bugs).
  2. Determine the source blueprint (if the spec came from a blueprint's feature argument, note the blueprint directory name; otherwise use `—`).
  3. Get today's date by running: `date -u +"%Y-%m-%d"`
  4. Append a new row to `system/specs/index.md` with: `| {spec_number} | {spec_type} | {description} | {blueprint} | done | {date} |`
