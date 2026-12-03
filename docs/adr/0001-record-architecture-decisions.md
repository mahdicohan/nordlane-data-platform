# ADR-0001: Record architecture decisions as ADRs

- **Status:** Accepted
- **Date:** 2026-12-03

## Context
The platform involves many tool choices (database, warehouse, orchestration, BI). The reasons behind each choice, the alternatives and the trade-offs should stay visible next to the code, so they can be reviewed and revisited later.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| No written decisions | Fast | Reasons get lost over time |
| Wiki or external document | Rich formatting | Lives outside the repo and drifts from the code |
| ADRs as Markdown in `docs/adr/` | Versioned with the code, reviewed in pull requests, short | Needs discipline to keep writing them |

## Decision
Every significant choice gets a short ADR in `docs/adr/`, numbered in order and based on `0000-template.md`. Each ADR compares at least two options (cost, complexity, scale, skills) and notes what would change at 100x volume.

## Consequences
- A decision is reviewed in the same pull request as the code that implements it.
- A replaced decision is not deleted. A new ADR supersedes it and links back to it.
