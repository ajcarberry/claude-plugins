# Procedure 01 — Order (Work-Order Intake & Routing)

Classify Complexity × Stakes, establish a safe feature branch, and initialize the `.factory/` traveler. Always invoke the resolved quoted `"<gate>"` script path from the plugin root with `--root "<repo>"`.

## Steps

1. **Inspect live repo state:** Run `"<gate>" status --root "<repo>" --json`.
   - If `pr_closed_or_merged` is `true` on an existing work order: archive and clean `.factory/` (`"<gate>" archive --root "<repo>"` → `"<gate>" clean --root "<repo>"`) instead of resuming finished work.
   - If an open PR exists and `foreign_pr` is `false`: resume at `procedures/10-pack.md` (PR feedback / CI iteration). If `foreign_pr` is `true`, stop and ask before touching someone else's PR.
   - If an active work order exists for this branch with no PR: resume at `state.current_step` (since `advance` moves the cursor to the active unfinished step).
2. **Branch safety (no worktree creation, no editor launch):**
   - If `on_default_branch` is `true`:
     - If `dirty` is `true`, stop and ask the user whether to stash, commit, or carry changes before branching.
     - Run `git fetch origin` (non-fatal if offline), then create a concise feature branch (`feat/`, `fix/`, `refactor/`, `docs/`, `chore/` + hyphenated slug <=50 chars) from the current base.
   - If already on a feature branch (e.g., an Orca worktree), use it as-is.
3. **Classify Complexity × Stakes:** Read `references/stakes.md`. Assign `stakes` (`low | standard | high`), `tier` (`1 | 2 | 3 | 4`), and `mode` (`full | plan-only | local-only | no-auto-ship`).
   - Any surface on the `high` list sets `stakes: high` and `tier: 4` regardless of diff size.
4. **Initialize traveler:** Run:
   `"<gate>" init --root "<repo>" --task "<verbatim task>" --stakes <stakes> --tier <tier> --base <default_branch> --mode <mode>`
   - Log the order and observable `Done When` acceptance criteria in `.factory/log.md`.
5. **Advance:** Run `"<gate>" next --root "<repo>"`. If `next_step` is `done` (e.g., `plan-only` on Tier 1–2), present the plan and stop; otherwise advance to `next_step` and proceed immediately.
