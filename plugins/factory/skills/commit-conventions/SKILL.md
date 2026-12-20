---
name: commit-conventions
description: >-
  Use when committing changes, drafting a commit message or pull request
  title and description, deciding what to stage together, or splitting a
  working tree into atomic commits — including checkpoint commits during build
  or upkeep work.
---

# Commit Conventions — Atomicity & Message Style

## Atomicity

One commit equals one reviewable, self-contained change that leaves the tree working.

- **Stage related changes together:** code, its tests, and its doc updates belong in one commit.
- **Split unrelated changes:** an incidental bug fix or cleanup belongs in its own commit.
- **Never `git add -A` blindly:** inspect `git status --porcelain` and exclude secrets, credentials, build output, and editor droppings.

## Message Style (Override Order)

The repository's own convention wins. Determine it in order:

1. **Documented:** `CONTRIBUTING.md`, commitlint/commitizen config, or `AGENTS.md` / `CLAUDE.md` — including files they import (`@path`) or link to for commits, code review, or contributing (e.g. `docs/reference/code-review.md`); open and read those files.
2. **Inferred:** `git log --oneline -20` — match the consistent style of *human* commits (do not copy bot-only formatting).
3. **Default:** Conventional commits (`type: subject` with `feat`, `fix`, `refactor`, `docs`, `style`, `perf`, `test`, `chore`; imperative mood, subject <=72 chars; body explains what and **why**, wrapped at 72).

## Pull Requests

- **Title:** same convention as the commit subject; for a multi-commit PR, summarize the whole change.
- **Body:** write it to a file and pass `--body-file`. Cover what changed and why, how it was validated (commands and results), and one `Closes #N` line per issue the PR fully resolves (`Refs #N` for partial).
- **Draft** when the change is not ready to merge; follow any PR template in `.github/` and any PR rules found via the override order above.
- **Nits:** follow the nit policy below.

## Project Overrides (Nit Policy & Shell Rules)

Read these from the owner's and project's instruction files (`AGENTS.md`, `CLAUDE.md`, and the files they link to) and from `nit_policy` / `shell_rules` in both `~/.agents/factory.json` and `<repo>/.agents/factory.json` (read each file: `config` in `factory-gate.sh status --json` shows only the merged value, where the repo replaces the global one). When sources disagree, the stricter rule wins and `shell_rules` from all sources add up.

- **Nit policy:** `"carry"` (default) lists `Nit:` items in the PR body; `"fix-or-drop"` fixes each nit before the PR or drops it, and leaves no nits or to-dos in the PR body.
- **Shell rules:** each `shell_rules` entry (or instruction-file rule about shell use, such as "no heredocs at all; write files with the file tool") is followed in every command you run. They only add to the hard rules below; they never relax them.

## Hard Rules

- **Never push unless explicitly requested or executing `/pack`.** Committing is local; pushing publishes.
- Do not amend or rebase commits that may already be pushed.
- Describe *what changed and why*, never process noise ("address review comments").
- Write multi-line messages to a temporary file and run `git commit -F <tmp-file>` (then remove the temp file). Never use heredocs (`<<`) or here-strings (`<<<`).
