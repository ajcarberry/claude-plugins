# Review Panel & Arbiter Protocol

Shared QA protocol used by **Redline** (blueprint review) and **Inspect** (implementation review).

## Principle: Maker ≠ Checker

The builder's context is biased by its own intentions. Independent QA checks the artifact cold against the blueprint, constraints, and real repository files.

## Provider Selection & Consent

Check `~/.agents/factory.json` and `<repo>/.agents/factory.json`:
- Multi-provider dispatch via Orca runs only when `multi_provider: true` is configured (or explicitly requested by the user) and the repository is not excluded.
- When running inside Orca (`ORCA_CLI_COMMAND` set) with multi-provider enabled, defer exact CLI syntax to Orca's version-matched `orchestration` skill.
- For Inspect, `multi_provider: true` in the owner's factory config is the owner's consent to start the reviewer(s) and arbiter the tier calls for, including when the factory itself runs inside a delegated worker whose harness forbids unrequested helpers. Do not stop to ask. If a different-provider worker cannot be started there, use the fallback below without asking.
- Rotate to providers different from the active author (`claude`, `codex`, `antigravity`). Check installed agents before dispatch (`orca agent installed`).
- Outside Orca or when multi-provider is disabled/unavailable, fall back cleanly to a fresh-context native subagent and record the fallback in provenance.

## Panel Depth by Tier

- **Tier 1 (`low`):** Quick inline pass over `git diff <base>...HEAD` (the brief's `Base:`) against the acceptance criteria. No worker spawned.
- **Tier 2–3 (`standard`):** **1 independent reviewer** covering spec compliance, bugs, regressions, pattern fit, and security.
- **Tier 4 (`high`):** **2 parallel independent reviewers** (different providers when available, else 2 fresh-context subagents), one lens each:
  1. Spec compliance, completeness, logic, edge cases, regressions.
  2. Adversarial security, auth, permissions, data integrity, migration safety, failure modes.

## Artifact Pinning & Isolation

- `factory-gate.sh brief --target blueprint|impl` writes the brief: pinned `HEAD` and base, the read-only rules, and the `FACTORY_SUPPRESS_SESSION_START: 1` line that keeps worker hooks from resuming the work order. It refuses a dirty tree. Pass the brief file to the reviewer.
- **Implementation (`/inspect`):**
  - Read-only code inspection: `--worktree current`. After every such reviewer returns, verify `git status --porcelain` is empty and `HEAD` is unchanged; halt immediately if violated.
  - When high-stakes reviewers execute tests or builds, or validation writes untracked files: use `--worktree new-child --setup skip`, verify the child checks out the pinned SHA and has dependencies ready before running tests.
- Set bounded deadlines; on stall/timeout at Tier 4 escalate to the user, at Tier 2–3 fall back to a fresh subagent with logged degraded provenance.

## What Blocks

The brief states the rule: a **`blocking`** finding is a real failure this work causes or makes worse, that nothing else prevents. Everything else is a **`nit`** (prefixed `Nit:`; never blocks; handled by the nit policy in `commit-conventions`). Drop what lint, types or tests already report. The gate records a block only with the reviewer's findings file, every field filled in, and holds the third review of a point until the builder has answered what we need to know and whether the work or the check is broken (`rethink`). Record a replacement that the reviewer confirmed with `record-review --confirms <its name>`.

## Disagreement, Arbiter & Recording

Never blindly average conflicting opinions — verify disputed claims directly against source code and tests:
- **Tier 2–3 (1 reviewer):** If the builder still disputes a `blocking` finding after checking the code, dispatch the **3rd provider** (if available; neither builder nor original reviewer) with the pinned SHA, finding, and rebuttal for a binding verdict.
- **Tier 4 (2 reviewers):** Both other providers already served on the panel — do not silently overrule a minority blocker; escalate unresolved disputes.
- **Any tier:** a dismissed or disputed blocker goes into the PR body verbatim with code-verified evidence, next to the exact reviewer provenance.
- **Record each pass once, after any arbitration** (an overruled blocker is recorded as `clean`): `"<gate>" record-review --root "<repo>" --target <impl|blueprint> --provider "<providers>" --verdict <clean|blocked> --head <SHA the reviewer named>` (when blocked, add `--findings <file with the reviewer's JSON array>`; for an inline pass, `--inline` instead of `--head`). The gate counts cycles from these records; when it prints the Andon line, stop and escalate. Standalone runs need no record.
