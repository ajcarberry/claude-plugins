---
name: ship
description: >-
  Verify fresh PR, CI, and tree-hash validation gates, merge the current branch's
  PR pinned to its reviewed commit, archive a compact traveler summary, and clean up
  .factory/. Never deletes worktrees.
disable-model-invocation: true
---

# Ship — Merge & Closeout

Close an open, validated PR cleanly without touching worktree or editor lifecycle.
Follow the shell rules in `commit-conventions` (Project Overrides) in every command you run.

## Workflow

Read and execute [11-ship.md](../../procedures/11-ship.md) in full.
- Merge only with the gate's `merge` command; it does the checks, the merge, and the closeout.
