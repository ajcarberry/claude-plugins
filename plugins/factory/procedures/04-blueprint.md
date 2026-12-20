# Procedure 04 — Blueprint (Specification & Tolerances)

Turn the problem and chosen architecture into an unambiguous, machine-verifiable blueprint.

## Steps

1. **Check project override first:** Look for `specs/TEMPLATE.md` in the repository; if present, follow its structure while still ensuring machine-verifiable `Done When` checks. Otherwise use `templates/blueprint.md`.
2. **Draft three disciplined sections:**
   - **Problem (<=1 page, ~400 words):** Audience, numbered forces grounded in evidence, outcome-based objectives (`OBJ-1`, `OBJ-2` citing forces), explicit out-of-scope, **Invariants (must never break)**, and assumptions. No `TBD` allowed here.
   - **Proposal (<=1 page, ~400 words):** Strictly functional and user-oriented — what the behavior becomes, traceable to objectives (`(OBJ-1)`). No tech stack, file paths, or internal architecture here. No `TBD` allowed.
   - **Implementation & Tolerances:**
     - **Done When:** One concrete, observable, machine-verifiable check per objective (test, CLI exit/output, HTTP check, browser state).
     - **Technical Plan:** Real file paths, contracts, interfaces, migration/rollback steps. Add `## Work Cells` only if 3+ genuinely decoupled parallel modules exist (each cell: goal, files in scope, contracts, Done-When check, capability tier).
3. **Write artifact:** Save to `.factory/spec.md` (and copy to `specs/<slug>.md` when creating a durable project blueprint or running standalone `/blueprint`).
4. **Re-check stakes:** If the blueprint reveals any high-stakes surface, upgrade via `factory-gate.sh set-stakes --stakes high`.
5. **Advance:** Move to `procedures/05-redline.md`.
