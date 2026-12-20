# Procedure 08 — Validate (QA Bench & Tree-Hash Stamp)

Prove the committed state works end-to-end and write the content-addressed tree-hash validation stamp.

## Steps

1. **Require a clean working tree:** Run `git status --porcelain`. If uncommitted edits exist, commit them cleanly (per `commit-conventions`) before validating.
2. **Snapshot tree before checks:** Run `plugins/factory/scripts/factory-gate.sh stamp-begin --root <repo>`. This locks `HEAD^{tree}`, `HEAD`, and the current branch; any edit during validation will invalidate the run.
3. **Check project override first:** Look in order for:
   1. `.agents/validation.md`
   2. `.claude/validation.md`
   3. Project skill named `validation` (`.agents/skills/validation/` or `.claude/skills/validation/`)
   If found, defer to it entirely.
4. **Default validation suite (when no override exists):** Run fresh in the current checkout:
   - **Build / compile** (if applicable)
   - **Test suite:** Discover in order: command named in `AGENTS.md` / `CLAUDE.md` → `Makefile` `test` target → `package.json` `scripts.test` → `go test ./...` → `pytest` (first match).
   - **Lint / typecheck** (if configured)
   - **Observable end-to-end check:** Exercise the changed surface directly (CLI run, HTTP request, rendered page/screenshot) matched to what changed.
   - **When `stakes: high`:** Directly exercise the risky surface (auth flow, migration on copied data) and back up before anything destructive.
5. **Handle outcome:**
   - **Any failure:** Do NOT stamp clean. Trace root cause (`references/root-cause.md`), fix in `/build`, commit, and re-run from Step 1.
   - **All checks green:** Run `plugins/factory/scripts/factory-gate.sh stamp-clean --root <repo>`, log the exact commands + results to `.factory/log.md`, and advance to `procedures/09-inspect.md` (when inside `/factory`; stop and report when invoked standalone via `/validate`).
