# Procedure 05 — Redline (Blueprint Review Panel)

Stress-test the blueprint before a single test or line of production code is written. Follows `references/review-panel.md`.

## Steps

1. **Select panel depth by tier:**
   - Tier 3 (`standard`): 1 independent reviewer.
   - Tier 4 (`high`): 2 parallel independent reviewers (different providers when multi-provider is enabled via Orca; else 2 fresh-context subagents with distinct lenses: correctness/completeness vs. security/data/failure-modes).
2. **Write the brief:** run `"<gate>" brief --root "<repo>" --target blueprint` (standalone `/blueprint`: add `--out <file outside the repo>`). It pins the commit and writes the read-only rules. Below its marker, add the blueprint path if it is not `.factory/spec.md`, the ADR path if any, and this checklist:
     1. Are `Problem` and `Proposal` crisp, free of `TBD`, and grounded in real codebase constraints?
     2. Are `Invariants` and failure modes (auth, concurrency, partial failures, rollback, migration safety) covered?
     3. Is every `OBJ-N` backed by a concrete, machine-verifiable `Done When` check?
     4. Are scope boundaries and contracts sharp enough for `/test-first` and `/build` without guessing?
3. **Resolve & converge (bounded <=2 cycles):**
   - Record each pass once, after any arbitration: `"<gate>" record-review --root "<repo>" --target blueprint --provider "<providers>" --verdict <clean|blocked> --blockers <n> --head <SHA the reviewer named>` (standalone runs need no record). The gate counts cycles from these records.
   - If `blocking` findings survive code verification: revise the blueprint, re-run `brief`, and re-run Redline.
   - When `record-review` prints the Andon line, stop and escalate to the user.
4. **Advance:** Once Redline passes with 0 unresolved blockers, check `"<gate>" next --root "<repo>"` (or stop cleanly if running standalone `/blueprint` or `plan-only`).
