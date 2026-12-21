# Procedure 09 — Inspect (Implementation QA Panel)

Run independent QA on the pinned, validated implementation commit before pushing or opening a PR. Read `references/review-panel.md` first; it holds the panel rules.

## Steps

1. **Pin the commit:** run `"<gate>" brief --root "<repo>" --target impl` (standalone `/inspect` without `.factory/`: add `--out <file outside the repo>`). It refuses a dirty tree and writes the pin, base, read-only rules and suppression line to `.factory/inspect-prompt.md`.
2. **Run the panel** for the tier on the pinned commit (`references/review-panel.md`: Provider Selection & Consent, Panel Depth, Isolation).
3. **Add task context** below the brief's marker: the blueprint path if any, what changed and why, and the acceptance criteria.
4. **Post-worker cleanliness check:** tree clean and `HEAD` unchanged, as in Artifact Pinning & Isolation there.
5. **Resolve findings & record provenance:**
   - Settle disputes and record the pass with `--target impl` (`references/review-panel.md`, Disagreement, Arbiter & Recording).
   - **Confirmed blockers:** fix in `procedures/07-build.md`, re-run `procedures/08-validate.md`, re-run `brief` (it re-pins and keeps your context), then re-run the reviewer.
   - **Nits:** follow the nit policy (`commit-conventions`, Project Overrides); do not block on them. If you fix a nit after the review, re-run `procedures/08-validate.md`, record an inline pass at the new `HEAD` (`record-review --inline`; the gate pushes only a commit with a recorded review), and list the commit in the PR body (SHA and what it changed). Re-run the reviewer instead if the commit changes behavior beyond the nit.
6. **Advance:** When clean (inside `/factory`), check `"<gate>" next --root "<repo>"` and move to the step it names. When invoked standalone via `/inspect`, report findings and stop.
