# Procedure 05 — Redline (Blueprint Review Panel)

Stress-test the blueprint before a single test or line of production code is written. Follows `references/review-panel.md`.

## Steps

1. **Select panel depth by tier:**
   - Tier 3 (`standard`): 1 independent reviewer.
   - Tier 4 (`high`): 2 parallel independent reviewers (different providers when multi-provider is enabled via Orca; else 2 fresh-context subagents with distinct lenses: correctness/completeness vs. security/data/failure-modes).
2. **Write pinned review spec to a file** (`.factory/redline-prompt.md` when an active work order exists, or a temp/scratch file outside the repo when running standalone `/blueprint` so `git status` stays clean — never use heredocs):
   - Point to the blueprint path (`.factory/spec.md` or `specs/<slug>.md`), ADR path if any, and current git SHA.
   - Forbid file edits, skill invocation, and sub-dispatching.
   - Checklist:
     1. Are `Problem` and `Proposal` crisp, free of `TBD`, and grounded in real codebase constraints?
     2. Are `Invariants` and failure modes (auth, concurrency, partial failures, rollback, migration safety) covered?
     3. Is every `OBJ-N` backed by a concrete, machine-verifiable `Done When` check?
     4. Are scope boundaries and contracts sharp enough for `/test-first` and `/build` without guessing?
   - Apply the independent-reviewer noise filter; return only verified `blocking` findings or `Nit:` items.
3. **Resolve & converge (bounded <=2 cycles):**
   - When attached to an active work order (`.factory/state.json` exists), record the verdict via `"<gate>" record-review --root "<repo>" --target blueprint ...`. Standalone runs keep review output in the session report without mutating `.factory/`.
   - If `blocking` findings survive code verification: revise the blueprint, increment `review_cycles` (when in a work order, `"<gate>" advance --root "<repo>" --step blueprint --bump review_cycles`), and re-run Redline.
   - If blockers remain unresolved after 2 cycles (deadlock), pull the Andon Cord and escalate to the user.
4. **Advance:** Once Redline passes with 0 unresolved blockers, check `"<gate>" next --root "<repo>"` (or stop cleanly if running standalone `/blueprint` or `plan-only`).
