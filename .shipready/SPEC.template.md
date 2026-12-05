# Spec: <project or feature name>

Keep this short. One page is the target. Update it when the decision changes, not after the fact.

## Problem

What is broken or missing, for whom, and how we know. One paragraph.

## Users and roles

| Role | What they may do | What they must never do |
| --- | --- | --- |
| <role> | <allowed operations> | <forbidden operations, e.g. read another user's data> |

## Goals

- <measurable outcome>

## Non-goals

- <what we explicitly will not build in this iteration>

## Data

| Entity | Sensitive? (none / personal / financial / secret) | Owner | Retention |
| --- | --- | --- | --- |
| <entity> | <class> | <role or service> | <period> |

Money-like values: state the type (integer minor units or fixed-point decimal), currency handling and rounding rule.

## Interfaces

Endpoints, events or screens, each with the role allowed to call it. Mark public ones explicitly; everything else requires authentication.

## Risks and abuse cases

| Risk or abuse case | Requirement ID(s) | Mitigation |
| --- | --- | --- |
| Caller reads another user's record by guessing an ID | SR-07 | Object-level authorization check plus test |
| Two concurrent transfers overdraw an account | SR-11 | Row lock or optimistic concurrency plus idempotency key |

## Acceptance checks

Each check is yes/no and maps to a test name or a manual step.

- [ ] <Given ..., when ..., then ...> (test: `<TestName>`)
- [ ] `preflight` exits 0 and the report has no `fail` or `could not run` rows.

## Open questions

- <question, owner, due date>
