---
name: factory
description: >-
  Run an end-to-end Software Factory work order (order, spike, decision, blueprint,
  redline, test-first, build, validate, inspect, pack, ship) or view the factory
  station map. Use when explicitly invoked to build, fix, refactor, or ship a task.
disable-model-invocation: true
---

# Factory — Work-Order Runner & Station Map

If invoked with no arguments or `help`, print the station map below and stop.

## Station Map

| Command (or `/factory:<name>` on Claude) | Purpose |
|---|---|
| `/factory <task>` | End-to-end autonomous work order (trims steps by Complexity × Stakes) |
| `/blueprint <idea>` | Standalone upstream design (`spike → decision → blueprint → redline`) |
| `/validate` | Standalone QA bench & tree-hash stamp |
| `/inspect` | Standalone pinned-commit QA review (multi-provider via Orca or fresh subagent) |
| `/commit` | Standalone atomic staging & commit (`git commit -F`) |
| `/ship` | Standalone merge & traveler closeout for an open PR |
| `/kaizen` | Post-ship 5-Whys harness hardening (sensors/linters first, `AGENTS.md` second) |
| `/upkeep [5s\|calibrate\|deps\|docs]` | Diagnostic plant maintenance router or targeted upkeep job |

## End-to-End Execution Loop

Resolve the plugin gate script path once relative to this loaded `SKILL.md` (`<plugin-root>/scripts/factory-gate.sh`, quoted for spaces) and keep the target project repository as `--root <repo>`. Load **only one procedure at a time**:

1. Run `"<gate>" status --root "<repo>" --json` and `"<gate>" next --root "<repo>"`. Honour the nit policy and shell rules from both factory config files and the instruction files in every step (see `commit-conventions`, Project Overrides).
2. Determine the active step:
   - No active work order → start at `order` (passing `--mode plan-only`, `local-only`, or `no-auto-ship` if requested).
   - Active work order resuming → resume `current_step` if unfinished, else `next_step`. Stop when `next_step` is `done`.
3. Load **only** the matching procedure from `<plugin-root>/procedures/`:
   - `order` → [01-order.md](../../procedures/01-order.md)
   - `spike` → [02-spike.md](../../procedures/02-spike.md)
   - `decision` → [03-decision.md](../../procedures/03-decision.md)
   - `blueprint` → [04-blueprint.md](../../procedures/04-blueprint.md)
   - `redline` → [05-redline.md](../../procedures/05-redline.md)
   - `test-first` → [06-test-first.md](../../procedures/06-test-first.md)
   - `build` → [07-build.md](../../procedures/07-build.md)
   - `validate` → [08-validate.md](../../procedures/08-validate.md)
   - `inspect` → [09-inspect.md](../../procedures/09-inspect.md)
   - `pack` → [10-pack.md](../../procedures/10-pack.md)
   - `ship` → [11-ship.md](../../procedures/11-ship.md)
4. After finishing a step, run `"<gate>" next --root "<repo>"`. Do what each `blocked_by` line's `Next:` says before publishing, and act on `notes` (a push or PR made without the gate). If `next_step` is `done`, run `"<gate>" advance --root "<repo>" --step done`, then stop and report; otherwise advance via `"<gate>" advance --root "<repo>" --step <next_step>` and continue.
5. **Andon Cord (stop and surface to the user only when):** genuine product/business ambiguity has no codebase answer, a persisted circuit breaker trips (3 strikes / a 3rd rework or CI cycle would be needed / push budget), a third-party upstream fork requires publication consent, or merging `stakes: high`.
