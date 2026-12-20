# Procedure 07 — Build (Fabricate Implementation & Package Checkpoints)

Implement the minimal, surgical production changes required to turn the failing checks from `/test-first` green. Reference `references/root-cause.md` and `references/tiers.md`.

## Steps

1. **Choose execution mode:**
   - **Direct (default):** Implement in-session for cohesive changes.
   - **Parallel work cells:** Only if `.factory/spec.md` defines 3+ genuinely decoupled modules with explicit contracts. Write each cell brief to `.factory/packets/P<N>.md` (scope, contracts, Done-When check, capability tier), dispatch independent cells in parallel, verify every cell asymmetrically by running its Done-When check fresh yourself (never trust a worker's report alone), and log results to `.factory/log.md`.
2. **Surgical fabrication discipline:**
   - Every changed line traces directly to the work order or blueprint. No drive-by refactors or speculative abstractions.
   - **Bug fixes & unexpected failures:** Follow `references/root-cause.md` — state the root cause in one sentence before editing, fix at the origin (not the symptom), and honor the **3-strikes Andon Cord** (3 failed attempts on the same failure → stop and escalate).
   - **Test-tampering guard:** Do not weaken assertions authored in `/test-first`. If a test genuinely encoded a mistaken expectation, have an independent reviewer (different provider when available) verify that the updated check still satisfies the blueprint's `Done When` tolerance before keeping it.
3. **Verify green + regressions:** Run the new tests and the surrounding regression suite fresh.
4. **Atomic checkpoint commits:** Follow the `commit-conventions` skill — stage related code and tests together, screen for secrets/strays, write commit messages to a temp file and pass `git commit -F <file>` (never heredocs, never push yet).
5. **User-facing docs check:** Follow the `writing-docs` skill — if user-facing behavior, CLI flags, config, or APIs changed, update the affected docs and commit cleanly. If internal-only, skip ("nothing to update" is normal).
6. **Advance:** Move directly to `procedures/08-validate.md`.
