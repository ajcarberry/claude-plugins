---
name: commit-conventions
description: >-
  Use when committing changes, drafting a commit message, deciding what to stage
  together, or splitting a working tree into atomic commits — including
  checkpoint commits during build or upkeep work.
---

# Commit Conventions — Atomicity & Message Style

## Atomicity

One commit equals one reviewable, self-contained change that leaves the tree working.

- **Stage related changes together:** code, its tests, and its doc updates belong in one commit.
- **Split unrelated changes:** an incidental bug fix or cleanup belongs in its own commit.
- **Never `git add -A` blindly:** inspect `git status --porcelain` and exclude secrets, credentials, build output, and editor droppings.

## Message Style (Override Order)

The repository's own convention wins. Determine it in order:

1. **Documented:** `CONTRIBUTING.md`, commitlint/commitizen config, or `AGENTS.md` / `CLAUDE.md`.
2. **Inferred:** `git log --oneline -20` — match the consistent style of *human* commits (do not copy bot-only formatting).
3. **Default:** Conventional commits (`type: subject` with `feat`, `fix`, `refactor`, `docs`, `style`, `perf`, `test`, `chore`; imperative mood, subject <=72 chars; body explains what and **why**, wrapped at 72).

## Hard Rules

- **Never push unless explicitly requested or executing `/pack`.** Committing is local; pushing publishes.
- Do not amend or rebase commits that may already be pushed.
- Describe *what changed and why*, never process noise ("address review comments").
- Write multi-line messages to a temporary file and run `git commit -F <tmp-file>` (then remove the temp file). Never use heredocs (`<<`) or here-strings (`<<<`).
