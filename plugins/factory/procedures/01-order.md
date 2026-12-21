# Procedure 01 — Order (Work-Order Intake & Routing)

Classify Complexity × Stakes, establish a safe feature branch, and initialize the `.factory/` traveler. Always invoke the resolved quoted `"<gate>"` script path from the plugin root with `--root "<repo>"`.

## Steps

1. **Inspect live repo state:** Run `"<gate>" status --root "<repo>" --json`.
   - If `pr_closed_or_merged` is `true` on an existing work order: archive and clean `.factory/` (`"<gate>" archive --root "<repo>"` → `"<gate>" clean --root "<repo>"`) instead of resuming finished work.
   - If an open PR exists and `foreign_pr` is `true`, stop and ask before touching someone else's PR. If `foreign_pr` is `"unknown"`, the lookup failed: fix what `pr_lookup_error` says and re-run `status`; if you cannot, stop and ask.
   - If an open PR exists, `foreign_pr` is `false`, and `has_work_order` is `true`: resume at `state.current_step` (`pack` for an order the factory already took to pack: PR feedback / CI iteration in `procedures/10-pack.md`).
   - If an active work order exists for this branch with no PR: resume at `state.current_step` (since `advance` moves the cursor to the active unfinished step).
   - **Adopt path** — an open PR exists (with `foreign_pr` `false`) or the branch already carries commits ahead of the base, and `has_work_order` is `false`: the change was built outside the factory. Continue with Steps 2–6 on the existing branch (Step 3 keeps it as-is), run the full tier route against the existing commits (`test-first` proves RED with the existing fix reverted; `build` only closes gaps the checks expose), and let `pack` push and rewrite the existing PR body (or open one if there is no PR yet). Log `adopted: <PR URL or branch>, <base>..HEAD` in `.factory/log.md`.
2. **Confirm the issue is still valid (when the task references an issue or bug report):** Read the report (`gh issue view <n>` or the linked text), then reproduce the problem or confirm each claim against source on the current base (`git fetch origin`, non-fatal if offline; read `origin/<base>`, not a stale checkout). Claims that do not hold are dropped from `Done When` and named in the final report.
   - **No longer valid** (nothing in the report reproduces on the current base): report the evidence (commands, output, file:line), change nothing (no traveler, no commits), and stop.
3. **Branch safety (no worktree creation, no editor launch):**
   - If `on_default_branch` is `true`:
     - If `dirty` is `true`, stop and ask the user whether to stash, commit, or carry changes before branching.
     - Run `git fetch origin` (non-fatal if offline), then create a concise feature branch (`feat/`, `fix/`, `refactor/`, `docs/`, `chore/` + hyphenated slug <=50 chars) from the current base.
   - If already on a feature branch (e.g., an Orca worktree), use it as-is.
4. **Classify Complexity × Stakes:** Read `references/stakes.md`. Assign `stakes` (`low | standard | high`), `tier` (`1 | 2 | 3 | 4`), and `mode` (`full | plan-only | local-only | no-auto-ship`).
   - Any surface on the `high` list sets `stakes: high` and `tier: 4` regardless of diff size.
5. **Initialize traveler:** Run:
   `"<gate>" init --root "<repo>" --task "<verbatim task>" --stakes <stakes> --tier <tier> --base <default_branch> --mode <mode>`
   - Log the order and observable `Done When` acceptance criteria in `.factory/log.md`.
6. **Advance:** Run `"<gate>" next --root "<repo>"`. If `next_step` is `done` (e.g., `plan-only` on Tier 1–2), present the plan and stop; otherwise advance to `next_step` and proceed immediately.
