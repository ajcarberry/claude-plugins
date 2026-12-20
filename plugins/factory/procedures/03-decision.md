# Procedure 03 — Decision (Set-Based Trade-Space Exploration & ADR)

Explore genuinely competing architectural options before committing to a blueprint, using Set-Based Concurrent Engineering (SBCE).

## Steps

1. **Frame the decision:** State the exact architectural fork, hard codebase constraints from `/spike`, and reversibility (two-way vs. one-way door).
2. **Generate diverse options (1 wave of 3 first):**
   - Assign **3 explicitly distinct lenses** to prevent mode collapse:
     - *Lens A:* Simplest / minimal incremental change
     - *Lens B:* Clean-slate / long-term maintainable architecture
     - *Lens C:* Low-risk / zero-migration or adversarial failure-mode lens
   - If `multi_provider: true` is enabled for this repo in `.agents/factory.json` / `~/.agents/factory.json` and running in Orca, dispatch **1 wave of 3 `fast`-tier workers across different providers** via Orca's `orchestration` skill (respecting Orca's ~4-worker concurrency limit; resolve fast-tier models dynamically, never hardcode IDs). Each worker returns **<=15 lines**: proposal, key trade-off, file refs, biggest risk.
   - Run a **2nd wave of 3** (rotated lenses: e.g., alternative data/API model, reuse/buy-vs-build, performance/scale) *only* if Wave 1 leaves unresolved competing approaches.
   - Outside Orca or when multi-provider is disabled, run 3 lens-partitioned `fast` native subagents (or analyze directly for small forks).
3. **Frontier synthesis (`deep` tier):** Verify option claims against actual codebase files from `/spike`. Eliminate options that violate hard constraints. Pick the strongest option with explicit reasoning.
4. **Record ADR:** Write `docs/decisions/NNNN-<slug>.md` using `templates/adr.md` (match existing numbering if `docs/decisions/` exists) and log the choice in `.factory/log.md`.
5. **Advance:** Move directly to `procedures/04-blueprint.md`.
