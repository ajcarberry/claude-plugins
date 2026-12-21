# Review Panel & Arbiter Protocol

Shared QA protocol used by **Redline** (blueprint review) and **Inspect** (implementation review).

## Principle: Maker ≠ Checker

The builder's context is biased by its own intentions. Independent QA checks the artifact cold against the blueprint, constraints, and real repository files.

## Provider Selection & Consent

Check `~/.agents/factory.json` and `<repo>/.agents/factory.json`:
- Multi-provider dispatch via Orca runs only when `multi_provider: true` is configured (or explicitly requested by the user) and the repository is not excluded.
- When running inside Orca (`ORCA_CLI_COMMAND` set) with multi-provider enabled, defer exact CLI syntax to Orca's version-matched `orchestration` skill.
- Rotate to providers different from the active author (`claude`, `codex`, `antigravity`). Check installed agents before dispatch (`orca agent installed`).
- Outside Orca or when multi-provider is disabled/unavailable, fall back cleanly to a fresh-context native subagent and record the fallback in provenance.

## Panel Depth by Tier

- **Tier 1 (`low`):** Quick inline pass over the diff. No worker spawned.
- **Tier 2–3 (`standard`):** **1 independent reviewer** covering spec compliance, bugs, regressions, pattern fit, and security.
- **Tier 4 (`high`):** **2 parallel independent reviewers** (different providers when available):
  1. Spec compliance, logic, edge cases, regressions.
  2. Adversarial security, auth, permissions, data integrity, migration safety.

## Artifact Pinning & Isolation

- **Blueprint (`/redline`):** Pin the blueprint path and current git SHA; forbid file edits, skill invocation, and sub-dispatching.
- **Implementation (`/inspect`):** Require a clean working tree (`git status --porcelain` empty) and pin `HEAD` SHA + base SHA in the spec file (never pass inline heredocs).
  - Include the explicit line `FACTORY_SUPPRESS_SESSION_START: 1` (and start the spec with `Read-only review worker — do not resume any work order or invoke plugin skills`) so worker hooks suppress active traveler context across all harnesses.
  - Read-only code inspection: `--worktree current`. After `worker_done`, verify `git status --porcelain` is empty and `HEAD` is unchanged; halt if violated.
  - When high-stakes reviewers execute tests or builds: use `--worktree new-child --setup skip`, verify the child checks out the pinned SHA and has dependencies ready before running tests.
- Set bounded deadlines; on stall/timeout at Tier 4 escalate to the user, at Tier 2–3 fall back to a fresh subagent with logged degraded provenance.

## Independent-Reviewer Noise Filter

Keep a finding only if another qualified engineer reading the same diff and project rules would independently flag it. Drop:
- Pre-existing issues on untouched lines
- Uncodified stylistic preferences
- Issues already covered by lint/typecheck/tests
- Unverified speculation (reviewers must read surrounding source files before reporting)

Classify surviving items as **`blocking`** (incorrect behavior, data loss, security flaw, broken contract, project-rule violation) or **`nit`** (prefixed `Nit:`, carried to PR body by default, or fixed or dropped under a `fix-or-drop` nit policy — see `commit-conventions`, Project Overrides).

## Disagreement & Arbiter Policy

Never blindly average conflicting opinions — verify disputed claims directly against source code and tests:
- **Tier 2–3 (1 reviewer):** If the builder still disputes a `blocking` finding after checking the code, dispatch the **3rd provider** (neither builder nor original reviewer) with the pinned SHA, finding, and rebuttal for a binding verdict.
- **Tier 4 (2 reviewers):** Both other providers already served on the panel — do not silently overrule a minority blocker. Record any dismissed or disputed blocker verbatim in the PR body with code-verified evidence, and escalate unresolved high-stakes disputes.
- Record every verdict with `factory-gate.sh record-review` and print exact reviewer provenance in the PR body.
