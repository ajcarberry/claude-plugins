---
name: ship
description: >-
  Verify fresh PR, CI, and tree-hash validation gates, merge the current branch's
  PR with --match-head-commit, archive a compact traveler summary, and clean up
  .factory/. Never deletes worktrees.
disable-model-invocation: true
---

# Ship — Merge & Closeout

Close an open, validated PR cleanly without touching worktree or editor lifecycle.
Follow the shell rules in `commit-conventions` (Project Overrides) in every command you run.

## Workflow

Read and execute [11-ship.md](../../procedures/11-ship.md) in full.
- Verify remote PR state, CI status, and local validation stamp fresh before merging.
- Always pass `--match-head-commit <head-sha>` and never use `--admin`.
- On `stakes: high` or when `auto_ship` is disabled, wait for explicit human confirmation enforced by the `PreToolUse` merge gate.
- Only archive and remove `.factory/` once GitHub confirms the PR is `MERGED`.
