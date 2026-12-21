# Procedure 06 — Test-First (Author Failing Acceptance Gauges)

Translate the blueprint's `Done When` tolerances (or Tier 1–2 brief acceptance criteria) into concrete failing checks *before* modifying production code. Reference `references/test-design.md`.

## Steps

1. **Read existing tests & harness first:** Match the repository's testing framework, helpers, naming, and style.
2. **Author failing checks (by surface):**
   - **Code with a test harness:** Write focused black-box unit, contract, or integration/E2E tests covering each `Done When` objective and key edge/error cases.
   - **Config, infra, CLI, UI, or docs with no test harness:** Define and run a concrete observable command or probe (HTTP status/body, CLI output, schema validation, rendered check) that demonstrates the gap today.
3. **Run and confirm RED for the right reason:**
   - Execute the new checks fresh.
   - Confirm they fail because the target behavior is missing/broken — not due to syntax errors, missing imports, or broken fixtures.
   - If a new check passes immediately, it is testing existing behavior — tighten or replace it.
   - **Already-built code (adopted branch/PR, or a fix that landed before this step):** prove RED against the code *without* the fix. First confirm the production files carry no uncommitted edits (`git status --porcelain -- <files>` empty; commit them otherwise), then check out the base version of the changed production files (`git checkout <base> -- <files>`), run the checks, confirm they fail for the right reason, then restore (`git checkout HEAD -- <files>`) and confirm green. Where reverting whole files is impractical, revert or mutate only the fix lines. A guard test that is green by design (it pins behavior the fix preserves) is valid once shown failing with the fix reverted or mutated; record which revert/mutation proved RED.
4. **Lock the acceptance contract:**
   - Record the exact failing check command(s) and output summary in `.factory/log.md`.
   - These checks form the specification contract for `/build`; `/build` must not silently weaken them to turn green.
5. **Advance:** Move directly to `procedures/07-build.md`.
