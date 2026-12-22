# Procedure 05 — Redline (Blueprint Review Panel)

Stress-test the blueprint before a single test or line of production code is written. Read `references/review-panel.md` first; it holds the panel rules.

## Steps

1. **Select the panel** by tier (`references/review-panel.md`, Panel Depth).
2. **Write the brief:** run `"<gate>" brief --root "<repo>" --target blueprint` (standalone `/blueprint`: add `--out <file outside the repo>`). It pins the commit and writes the read-only rules. Below its marker, add the blueprint path if it is not `.factory/spec.md`, the ADR path if any, and this checklist:
     1. Are `Problem` and `Proposal` crisp, free of `TBD`, and grounded in real codebase constraints?
     2. Are `Invariants` and failure modes (auth, concurrency, partial failures, rollback, migration safety) covered?
     3. Is every `OBJ-N` backed by a concrete, machine-verifiable `Done When` check?
     4. Are scope boundaries and contracts sharp enough for `/test-first` and `/build` without guessing?
3. **Resolve & converge (bounded <=2 cycles):**
   - Settle disputes and record the pass with `--target blueprint` (`references/review-panel.md`, Disagreement, Arbiter & Recording).
   - If `blocking` findings survive code verification: revise the blueprint, re-run `brief`, and re-run Redline.
4. **Advance:** Once Redline passes with 0 unresolved blockers, check `"<gate>" next --root "<repo>"` (or stop cleanly if running standalone `/blueprint` or `plan-only`).
