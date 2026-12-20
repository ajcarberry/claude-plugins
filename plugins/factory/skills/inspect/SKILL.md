---
name: inspect
description: >-
  Run a standalone independent QA inspection panel on the current branch's pinned
  commit (opt-in cross-provider via Orca or fresh-context subagent). Reports
  verified blocking findings and nits without pushing or merging.
disable-model-invocation: true
---

# Inspect — Standalone Implementation QA

Run an independent review against the base branch on the current pinned commit and stop with the verdict.
Follow the shell rules in `commit-conventions` (Project Overrides) in every command you run.
**Standalone boundary:** Even if an active `.factory/state.json` exists, running `/inspect` directly runs *only* inspection — never chain into pack or ship.

## Workflow

Read and execute Steps 1–4 of [09-inspect.md](../../procedures/09-inspect.md) (following [review-panel.md](../../references/review-panel.md)), then **STOP** and report:
- Pinned `HEAD` SHA and base ref inspected
- Reviewer provenance (provider(s) used or fresh-subagent fallback)
- Verified `blocking` findings (file:line, evidence, concrete fix)
- Carried `Nit:` items
- Confirmation that working tree remains clean and `HEAD` unchanged
