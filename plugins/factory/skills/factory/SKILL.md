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

| Command | Purpose |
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

When given a task (or resuming an active work order), execute deterministically one procedure at a time — **never load every procedure upfront**:

1. Run `../../scripts/factory-gate.sh status --json` and `../../scripts/factory-gate.sh next`.
2. Load **only** the procedure for the current/next step from `../../procedures/`:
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
3. Complete the loaded procedure, advance `.factory/state.json` via `factory-gate.sh advance --step <next>`, and continue seamlessly to the next enabled step on the route.
4. **Modifiers:** Respect `local only` (stop after `inspect`), `plan only` (stop after `redline`), or `no auto-ship` (stop after `pack`).
5. **Andon Cord (stop and surface to the user only when):** genuine product/business ambiguity has no codebase answer, a persisted circuit breaker trips (3 strikes / 2 rework or CI cycles / push budget), a third-party upstream fork requires publication consent, or merging `stakes: high`.
