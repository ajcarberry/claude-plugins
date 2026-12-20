# Procedure 01 — Order (Work-Order Intake & Routing)

Classify Complexity × Stakes, establish a safe feature branch, and initialize the `.factory/` traveler.

## Steps

1. **Inspect live repo state:** Run `plugins/factory/scripts/factory-gate.sh status --json`.
   - If `pr_closed_or_merged` is `true` on an existing work order: archive and clean `.factory/` (`factory-gate.sh archive` → `factory-gate.sh clean`) instead of resuming finished work.
   - If an open PR exists and `foreign_pr` is `false`: resume at `procedures/10-pack.md` (PR feedback / CI iteration). If `foreign_pr` is `true`, stop and ask before touching someone else's PR.
   - If an active work order exists for this branch with no PR: resume at the step returned by `factory-gate.sh next`.
2. **Branch safety (no worktree creation, no editor launch):**
   - If `on_default_branch` is `true`:
     - If `dirty` is `true`, stop and ask the user whether to stash, commit, or carry changes before branching.
     - Run `git fetch origin` (non-fatal if offline), then create a concise feature branch (`feat/`, `fix/`, `refactor/`, `docs/`, `chore/` + hyphenated slug <=50 chars) from the current base.
   - If already on a feature branch (e.g., an Orca worktree), use it as-is.
3. **Classify Complexity × Stakes:** Read `references/stakes.md`. Assign `stakes` (`low | standard | high`) and `tier` (`1 | 2 | 3 | 4`).
   - Any surface on the `high` list sets `stakes: high` and `tier: 4` regardless of diff size.
4. **Initialize traveler:** Run:
   `factory-gate.sh init --root <repo> --task "<verbatim task>" --stakes <stakes> --tier <tier> --base <default_branch>`
   - Log the order and observable `Done When` acceptance criteria in `.factory/log.md`.
5. **Advance:** Run `factory-gate.sh next` and proceed immediately to the next procedure on the route (zero human pause unless the request itself has irreconcilable business/product ambiguity).
