---
name: kaizen
description: >-
  Run a post-ship 5-Whys harness hardening pass after an escaped defect, tough
  QA catch, or recurring review finding. Upgrades deterministic sensors first
  (linters, tests, CI checks) and minimal AGENTS.md rules second.
disable-model-invocation: true
---

# Kaizen — Harness Hardening Loop

Turn a real defect, surprise, or recurring review finding into a permanent factory upgrade so that *class* of failure cannot recur. Run only when something actually escaped or tripped QA — never as empty ceremony on clean runs.
Follow the shell rules in `commit-conventions` (Project Overrides) in every command you run.

## Workflow

1. **Name the escaped defect:** Identify the exact failure (from the user's prompt, recent PR review comments, or archived traveler log under `$(git rev-parse --git-common-dir)/factory-archive/`).
2. **5-Whys to structural cause:** Ask *why* the defect passed local tests, validation, and inspection. Stop when you reach a missing **sensor**, **invariant**, or **contract** — not "be more careful."
3. **Pick the strongest Poka-Yoke layer (strict preference order):**
   1. **Mechanical sensor (preferred):** Add a linter rule, type constraint, CI path/check trigger, boundary assertion, or reusable regression test helper so the mistake fails automatically.
   2. **Validation definition:** Add a concrete check to `.agents/validation.md`.
   3. **Minimal rule (last resort):** Add **one crisp, verifiable line** to `AGENTS.md` (and prune any obsolete or contradictory line to keep the file lean).
4. **Verify & package:** Prove the new sensor actually catches the failure class (reproduce fail → pass), run the test suite fresh, and commit cleanly per `commit-conventions` (`git commit -F`). Never push unasked.
5. **Report:** State the failure class closed, the exact sensor or rule added, and fresh verification output.
