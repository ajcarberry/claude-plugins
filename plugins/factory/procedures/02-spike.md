# Procedure 02 — Spike (Partitioned Discovery)

Map real files, constraints, integration points, and hidden risks before designing. Leave the working tree clean.

## Steps

1. **Scope the unknowns:** List the concrete questions that must be answered before choosing an architecture or writing a blueprint (callers, data models, auth boundaries, test setup, external dependencies).
2. **Wide partitioned scouting (Tier 3–4):**
   - Split the repository/systems into **4–8 disjoint read-only slices** (e.g., entrypoints, data layer, tests, CI/config, git history of the area, docs).
   - Dispatch `fast`-tier read-only subagents in parallel (see `references/tiers.md`), one per slice. Each scout returns **<=15 lines**: verified file paths, line references, constraints, and risks.
   - For small scopes, read directly without spawning scouts.
3. **Verify & check stakes:** Verify critical findings directly in source files. If discovery uncovers a high-stakes surface (auth, payments, secrets, migrations, prod infra), immediately upgrade via `factory-gate.sh set-stakes --stakes high`.
4. **Record findings:** Append a concise `## Spike Findings` summary (constraints, risks, affected files) to `.factory/log.md` (or `.factory/spike.md` if >30 lines). Ensure `git status --porcelain` is clean.
5. **Advance:** If competing architectural options exist, advance to `procedures/03-decision.md`; otherwise advance to `procedures/04-blueprint.md`.
