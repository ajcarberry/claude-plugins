# Procedure 11 — Ship (Merge, Archive Traveler & Closeout)

Merge a validated, inspected PR and cleanly close the work order. Never delete worktrees — leave workspace lifecycle to Orca or the user.

## Steps

1. **Fresh Go-for-Ship Verification (never from memory):**
   - Run `factory-gate.sh status --json`. Confirm:
     1. PR exists, is open, `foreign_pr` is `false`, and `mergeable` is not `CONFLICTING`.
     2. Remote `headRefOid` matches local `HEAD` SHA (`git rev-parse HEAD`).
     3. Working tree is clean and `.factory/validation-stamp` matches current `HEAD^{tree}`, `HEAD`, and branch.
     4. CI checks are green (or explicitly none configured on an owned personal repo).
   - If the PR is still a draft and ready to ship, mark ready via `gh pr ready <n>` first.
   - If any gate fails, report the exact blocker and return to `procedures/10-pack.md`.
2. **Stakes & Merge Policy:**
   - If `stakes: high` or `auto_ship: false`, the `PreToolUse` hook enforces human confirmation (`ask` / `force_ask` / Codex deny). Show PR URL, diff stat, and target branch clearly.
   - Detect the repo's allowed merge method (`gh repo view --json squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed`): if only one is enabled use it; otherwise default to `--squash`.
3. **Merge (head-pinned, never admin-bypass):**
   - Run: `gh pr merge <n> --<method> --match-head-commit <head-sha> --delete-branch`
   - Never use `--admin`. On conflict or branch-protection rejection, report GitHub's exact message and stop.
   - If the repo uses a merge queue and `gh pr merge` enqueues (`auto_merge` / queued), record queued state and report clearly instead of assuming immediate merge.
4. **Archive Traveler & Clean `.factory/`:**
   - Only after merge is confirmed (`gh pr view <n> --json state` == `MERGED`):
     - Run `factory-gate.sh archive --root <repo>` to save the compact audit summary under `$(git rev-parse --git-common-dir)/factory-archive/`.
     - Run `factory-gate.sh clean --root <repo>` to remove `.factory/`.
5. **Report:** Output merged PR URL, merge method, archived traveler path, and note `/kaizen` if anything escaped or surprised during the run.
