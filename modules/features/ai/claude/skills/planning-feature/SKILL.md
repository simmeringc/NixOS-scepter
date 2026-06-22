---
name: planning-feature
description: Plan a new feature systematically — requirements, design decisions, implementation steps, and test plan. Use when the user describes a new feature to build and wants a structured plan before coding starts.
user-invocable: true
---

# Feature Planning

Create a new plan to implement the `Feature` using the exact specified markdown `Plan Format`. Follow the `Instructions` to create the plan use the `Relevant Files` to focus on the right files.

## Instructions

- IMPORTANT: You're writing a plan to implement a net new feature based on the `Feature` that will add value to the application.
- IMPORTANT: The `Feature` describes the feature that will be implemented but remember we're not implementing a new feature, we're creating the plan that will be used to implement the feature based on the `Plan Format` below.
- Determine the next global spec number by checking existing files across `system/specs/features/` and `system/specs/bugs/`. The first spec is `001`, then `002`, etc. Numbers are shared across features and bugs to form a single linear timeline.
- Create the plan in the `system/specs/features/` directory with filename: `{NNN}-{description}.md`
  - `{NNN}` is the zero-padded global spec number (001, 002, 003, etc.)
  - `{description}` is a short kebab-case name based on the feature (e.g., "product-catalog-shared-cart", "checkout-snapshot", "order-history").
- Get the actual timestamp for the Metadata block by running: `date -u +"%Y-%m-%dT%H.%M.%S"`
- Use the `Plan Format` below to create the plan. 
- Research the codebase to understand existing patterns, architecture, and conventions before planning the feature.
- IMPORTANT: Replace every <placeholder> in the `Plan Format` with the requested value. Add as much detail as needed to implement the feature successfully.
- Use your reasoning model: THINK HARD about the feature requirements, design, and implementation approach.
- Follow existing patterns and conventions in the codebase. Don't reinvent the wheel.
- Design for extensibility and maintainability.
- IMPORTANT: Every feature plan MUST define both `Deliverables` and `Constraints`. Deliverables are the concrete, verifiable outcomes that prove the feature is complete. Constraints are the boundaries and rules that must be respected during implementation.
- **Cross-reference format**: When referencing blueprint features (from `system/specs/blueprints/`), always use the full code format `T{NNN}-ST{NN}` (e.g., `T002-ST01`, `T001-ST03`). Never use informal references like "Feature 1" or "Blueprint 2, Feature 3."
- Start your research by reading the `README.md` file.

## Plan Format

```md
# Feature: <feature name>

## Metadata
- timestamp: `{timestamp}`
- spec_type: `feature`
- spec_number: `{NNN}`
- description: `{description}`

## Feature Description
<describe the feature in detail, including its purpose and value to users>

## User Story
As a <type of user>
I want to <action/goal>
So that <benefit/value>

## Problem Statement
<clearly define the specific problem or opportunity this feature addresses>

## Solution Statement
<describe the proposed solution approach and how it solves the problem>

## Relevant Files
Use these files to implement the feature:

<find and list the files that are relevant to the feature describe why they are relevant in bullet points. If there are new files that need to be created to implement the feature, list them in an h3 'New Files' section.>

## Implementation Plan
### Phase 1: Foundation
<describe the foundational work needed before implementing the main feature>

### Phase 2: Core Implementation
<describe the main implementation work for the feature>

### Phase 3: Integration
<describe how the feature will integrate with existing functionality>

## Step by Step Tasks
IMPORTANT: Execute every step in order, top to bottom.

<list step by step tasks as h3 headers plus bullet points. use as many h3 headers as needed to implement the feature. Order matters, start with the foundational shared changes required then move on to the specific implementation. Include creating tests throughout the implementation process.>

## Testing Strategy
### Unit Tests
<describe unit tests needed for the feature>

### Regression Tests
<describe regression tests needed to ensure existing functionality is not broken>

### E2E Tests
<describe E2E tests needed for the feature>

### Edge Cases
<list edge cases that need to be tested>

## Deliverables
<list the concrete, verifiable outcomes that prove the feature is complete. Each deliverable should be something a developer can check or demonstrate. For back-end features, these are database state, API responses, service function behavior, etc. For UI features, these are what the user sees and can interact with. Be specific.>

## Constraints
<list the boundaries and rules that must be respected during implementation. These include: compatibility requirements with existing code, patterns that must be followed, things that must NOT change, performance requirements, security requirements, and any other guardrails. Be explicit about what is off-limits or non-negotiable.>

## Notes
<optionally list any additional notes, future considerations, or context that are relevant to the feature that will be helpful to the developer>
```

## Feature

$ARGUMENTS

## Report

- IMPORTANT: Return exclusively the path to the plan file created and nothing else.