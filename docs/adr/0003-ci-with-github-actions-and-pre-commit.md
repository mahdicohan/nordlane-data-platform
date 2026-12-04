# ADR-0003: Checks with pre-commit locally and GitHub Actions in CI

- **Status:** Accepted
- **Date:** 2026-12-03

## Context
Every change goes through a pull request. Formatting problems, leaked secrets, broken Dockerfiles and a database image that does not start should be caught before merge, the same way on the laptop and on the server. The setup must be free.

## Options considered

**Local hooks**

| Option | Pros | Cons |
|---|---|---|
| pre-commit | Widely used, one config for many languages, also runs in CI | Needs Python on the machine |
| Husky / lefthook | Popular in Node projects | Node or Go specific, less common in data teams |
| prek | Faster, compatible with pre-commit configs | Younger project |
| No hooks, CI only | Nothing to install | Problems show up only after pushing |

**CI**

| Option | Pros | Cons |
|---|---|---|
| GitHub Actions | Free for public repos, built into the repository | Tied to GitHub |
| GitLab CI / Jenkins | Flexible | Separate hosting or migration needed |

## Decision
pre-commit runs the same hooks locally and in CI: whitespace and line endings, YAML syntax, large files, private keys, gitleaks secret scan, hadolint for Dockerfiles, and a Conventional Commits check on commit messages. GitHub Actions runs these hooks and builds the database image and runs its smoke test on every pull request. Dependabot opens pull requests for new versions of actions and base images.

## Consequences
- A pull request can only be merged when both CI jobs pass (enforced with a branch ruleset).
- Hook and action versions are pinned. Updates arrive as reviewed pull requests, not silently.
- Actions are pinned by version tag. Pinning by commit SHA is stricter and is a later hardening step.
- **At 100x scale (team size and repo size) we would change:** run jobs only for changed paths, cache Docker layers between runs, and pin actions by commit SHA.
