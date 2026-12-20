---
name: upkeep
description: >-
  Run a diagnostic 5S and Total Productive Maintenance audit across codebase
  entropy, test/CI/harness calibration, dependencies, and docs — or execute a
  targeted job (5s, calibrate, deps, docs).
disable-model-invocation: true
---

# Upkeep — Diagnostic Plant Maintenance Router

Fight codebase and harness entropy across all four maintenance surfaces.
Follow the shell rules in `commit-conventions` (Project Overrides) in every command you run.

## Mode Selection

- Explicit target given → load and execute **only** that procedure:
  - `5s` → [5s.md](../../procedures/upkeep/5s.md) (dead code, unused exports/files, orphaned flags, boundary drift, stale TODOs)
  - `calibrate` → [calibrate.md](../../procedures/upkeep/calibrate.md) (flaky/brittle tests, CI triggers, `AGENTS.md` bloat & contradictions, validation commands)
  - `deps` → [deps.md](../../procedures/upkeep/deps.md) (unused/vulnerable/outdated packages, deprecated APIs, stale env vars/configs)
  - `docs` (or `docs review <path>`) → [docs.md](../../procedures/upkeep/docs.md) (doc drift repair or focused accuracy audit)
- No target given → run **Diagnostic Triage** below.

## Diagnostic Triage (No Arguments)

1. Run a fast, read-only health scan (`fast` tier) checking all four surfaces:
   - **5S:** Recent churn hotspots, obvious dead files/exports, stale TODOs.
   - **Calibrate:** `AGENTS.md` size/accuracy, documented validation commands, CI workflow triggers, obvious `sleep`/flaky patterns in tests.
   - **Deps:** Manifests vs. imports, outdated/vulnerable packages, `.env.example` drift.
   - **Docs:** Recent commits vs. `docs/` and `README.md`, broken relative markdown links.
2. Rank findings by real engineering payoff (highest leverage first). If everything is healthy, report "Plant is clean" and stop.
3. If the user asked for `report only`, present the ranked maintenance report and stop. Otherwise execute the highest-payoff procedure(s) in order, verifying every change with fresh tests and packaging small atomic commits via `commit-conventions`.
