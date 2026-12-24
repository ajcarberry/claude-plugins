---
name: validate
description: >-
  Run the standalone QA validation bench (project override or build, test, lint,
  and end-to-end check) on a clean tree and write the content-addressed tree-hash
  validation stamp. Never pushes, opens PRs, or merges.
disable-model-invocation: true
---

# Validate — Standalone QA Bench

Run validation on the current checkout and stop with a clear pass/fail report.
Follow the shell rules in `commit-conventions` (Project Overrides) in every command you run.
**Standalone boundary:** Even if an active `.factory/state.json` exists, running `/validate` directly runs *only* validation — never chain into inspect, pack, or ship.

## Workflow

Read and execute [08-validate.md](../../procedures/08-validate.md) through Step 4, then **STOP** and report:
- Which definition ran (project override path or discovered defaults)
- Every command executed with fresh exit status and concise output summary
- Whether the tree-hash validation stamp was written clean (`HEAD` SHA + branch) or left unstamped due to failures
