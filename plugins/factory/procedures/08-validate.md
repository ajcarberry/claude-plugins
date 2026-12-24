# Procedure 08 — Validate (QA Bench & Tree-Hash Stamp)

Prove the committed state works end-to-end and write the content-addressed tree-hash validation stamp. Always invoke the resolved quoted `"<gate>"` script path from `<plugin-root>/scripts/factory-gate.sh` with `--root "<repo>"`.

## Steps

1. **Require a clean working tree:** Run `git status --porcelain`. If uncommitted edits exist, commit them cleanly (per `commit-conventions`) before validating.
2. **Find the project's checks.** Look in order for:
   1. `.agents/validation.md`
   2. `.claude/validation.md`
   3. Project skill named `validation` (`.agents/skills/validation/` or `.claude/skills/validation/`)
   If found, defer to it entirely. Otherwise use:
   - **Build / compile** (if applicable)
   - **Test suite:** Discover in order: command named in `AGENTS.md` / `CLAUDE.md` → `Makefile` `test` target → `package.json` `scripts.test` → `go test ./...` → `pytest` (first match).
   - **Lint / typecheck** (if configured)
   - **Observable end-to-end check:** Exercise the changed surface directly (CLI run, HTTP request, rendered page/screenshot) matched to what changed.
   - **When `stakes: high`:** Directly exercise the risky surface (auth flow, migration on copied data) and back up before anything destructive.
3. **Run them through the gate:** first do any check that has no exit code (looking at a rendered page). Then run `"<gate>" validate --root "<repo>" --check '<command>' --check '<command>'`, with every command in one call. The gate runs them, reads their exit codes, and writes the stamp only when all pass. Add `--parallel` when they can run at the same time. It remembers the checks, so a re-run needs no `--check`; `--drop '<command>'` removes one that the user or a confirmed replacement released (`references/root-cause.md`), and `stamp-fail` withdraws a stamp.
4. **Handle outcome:**
   - **Any failure:** Classify it before acting:
     - **Environment flake (unrelated to the diff)** only when all hold: the failing check's module, fixtures, and config are untouched by `git diff --name-only <base>...HEAD`; it passes when run alone on the same tree; and the failure is environmental (a lock held by another process, a wall-clock timeout under load), not an assertion about changed behavior. Record it via `"<gate>" advance --root "<repo>" --bump flake_reruns`, let load settle (do not re-run in a tight loop), and re-run from Step 1. When the gate refuses the bump (2 re-runs per work order), stop and surface the failing check, the isolated-pass and untouched-module evidence to the user; record it under `## Flakes` in `.factory/log.md` and draft an issue for the flake (file it only with the user's go-ahead). Never skip, retry-wrap, or weaken the check to get green.
     - **Anything else:** Trace root cause (`references/root-cause.md`), fix in `/build`, commit, and re-run from Step 1.
   - **All checks green:** Log exact commands + results to `.factory/log.md` (when an active work order exists), and advance to `procedures/09-inspect.md` (when inside `/factory`; stop and report when invoked standalone via `/validate`).
