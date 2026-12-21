# Procedure 11 — Ship (Merge, Archive Traveler & Closeout)

Merge a validated, inspected PR and cleanly close the work order. Never delete worktrees — leave workspace lifecycle to Orca or the user.

## Steps

1. **Show what will merge:** PR URL, diff stat, and target branch.
2. **Merge:** run `"<gate>" merge --root "<repo>"`, with `<repo>` written out as a literal path. It checks the stamp, review, PR, and CI fresh, readies a draft, picks an allowed method, merges pinned to `HEAD`, then archives and removes `.factory/`. On a refusal, do what its `Next:` says; fixes go back through `procedures/10-pack.md`.
   - **Approval:** when `auto_ship_allowed` is `false` (always at `stakes: high`), a hook asks the user to approve this command. Where the harness cannot ask, it is denied: give the user the command to run themselves. The hook asks whenever it cannot tell which order a command is for, so give one `merge` one `--root`; a command that only mentions the gate's merge (`grep`, `echo`) can trigger it too.
   - **Merge queue:** if it prints that the PR is queued, report that and stop. Run it again once GitHub has merged the PR.
3. **Report:** Output merged PR URL, merge method, archived traveler path, any `Note:` the gate printed, and note `/kaizen` if anything escaped or surprised during the run.
