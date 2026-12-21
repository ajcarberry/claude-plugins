---
name: commit
description: >-
  Stage related changes atomically, screen for secrets or build artifacts, draft
  the commit message in the repository's convention, confirm, and commit locally
  using git commit -F. Never pushes.
disable-model-invocation: true
---

# Commit — Standalone Atomic Packaging

Follow the `commit-conventions` skill for atomicity, message style and Project Overrides (shell rules). This skill runs the interactive local commit workflow and **never pushes**.

## Workflow

1. **Survey:** Run `git status --porcelain`, `git diff --stat`, `git diff --cached --stat`, and `git log --oneline -15`.
   - Nothing modified and nothing staged → report "nothing to commit" and **STOP**.
   - Review the full diff and untracked files. Flag any possible secret, credential, build artifact, or editor file — never stage these silently.
2. **Group:** Apply `commit-conventions` atomicity rules:
   - One coherent change → one commit.
   - Unrelated changes present → propose how to split files/hunks per commit with draft subjects and confirm with the user before staging.
   - Respect already-staged changes as the user's grouping (mention if a staged change appears to omit its tests).
3. **Draft Message:** Determine style via the override order (documented → inferred from human git log → conventional default). Incorporate any user message hint as content guidance.
4. **Confirm & Execute:** Show the exact commit message(s) in a code block and list any flagged strays, then ask the user to confirm (`commit / edit / cancel`).
   - On approval, per group: stage exact paths (`git add <paths>`), write the message to a temp file with your file tool, commit with `git commit -F <tmp-file>` (never heredocs), remove the temp file, and print the short hash and subject.
   - **Never push** and never pass `--no-verify` unless explicitly requested.
