# Upkeep Procedure — Calibrate (Tests, CI & Agent Harness Health)

Keep the factory's sensors — tests, CI workflows, validation docs, and `AGENTS.md` / project skills — accurate, fast, and free of bloat or contradictions.

## Steps

1. **Audit Agent Harness & Context Budget:**
   - Inspect `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `.agents/validation.md`, and project skills/hooks.
   - Flag: bloated repo overviews (>200 lines), stale file paths or renamed commands, rules duplicating an existing linter ("lint leakage"), contradictory instructions across files, broken relative markdown links, or missing `CLAUDE.md` → `@AGENTS.md` bridge.
2. **Calibrate Validation & CI Sensors:**
   - Execute every command documented in `AGENTS.md` and `.agents/validation.md` fresh; flag any command that fails or no longer exists.
   - Check CI workflow triggers (e.g., path filters that accidentally skip script/code changes).
   - Scan tests for obvious flakiness indicators (`sleep`, wall-clock dependencies, shared mutable temp paths, mock-only assertions that never exercise real logic).
3. **Repair & Verify:**
   - Trim stale/redundant rules, fix dead links, repair drifted validation commands, and replace deterministic test flakes (`references/test-design.md`).
   - Re-run tests and linters fresh to prove every sensor passes cleanly.
   - Commit per `commit-conventions` (`git commit -F <file>`). Never push unasked.
4. **Report:** Summarize harness rules pruned/fixed, sensor checks verified, and any CI or test improvements needing human sign-off.
