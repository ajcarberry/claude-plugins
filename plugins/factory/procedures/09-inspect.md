# Procedure 09 — Inspect (Implementation QA Panel)

Run independent QA on the pinned, validated implementation commit before pushing or opening a PR. Follows `references/review-panel.md`.

## Steps

1. **Pin the commit:** run `"<gate>" brief --root "<repo>" --target impl` (standalone `/inspect` without `.factory/`: add `--out <file outside the repo>`). It refuses a dirty tree and writes the pin, base, read-only rules and suppression line to `.factory/inspect-prompt.md`.
2. **Run panel scaled by tier (`references/stakes.md`):**
   - **Tier 1 (`low`):** Quick inline pass over `git diff <base>...HEAD` (the brief's `Base:`) against acceptance criteria.
   - **Tier 2–3 (`standard`):** 1 independent reviewer (different provider via Orca when `multi_provider` is enabled, else fresh-context subagent) inspecting the pinned commit.
   - **Tier 4 (`high`):** 2 parallel independent reviewers (correctness/spec lens + adversarial security/data lens). Use `--worktree new-child --setup skip` if reviewers execute tests; verify SHA and dependencies first.
   - **Consent:** `multi_provider: true` in the owner's factory config is the owner's consent to start the reviewer(s) and arbiter this tier calls for, including when the factory itself runs inside a delegated worker whose harness forbids unrequested helpers. Do not stop to ask. If a different-provider worker cannot be started there, use a fresh-context subagent without asking and record the fallback in provenance.
3. **Add task context** below the brief's marker: the blueprint path if any, what changed and why, and the acceptance criteria. If validation writes untracked files, run the reviewer in `--worktree new-child` (`references/review-panel.md`).
4. **Post-worker cleanliness check:** After every `--worktree current` reviewer returns, verify `git status --porcelain` is empty and `HEAD` SHA is unchanged; halt immediately if the reviewer modified the tree.
5. **Resolve findings & record provenance (bounded <=2 cycles):**
   - Verify disputed claims directly against source/tests.
   - On Tier 2–3, if a `blocking` finding remains disputed after checking code, dispatch the **3rd provider** (if available) as arbiter on the pinned SHA + finding + rebuttal.
   - On Tier 4, never silently overrule a minority blocker — disclose verbatim with evidence and escalate if unresolved.
   - Record each pass once, after any arbitration (an overruled blocker is recorded as `clean`): `"<gate>" record-review --root "<repo>" --target impl --provider "<providers>" --verdict <clean|blocked> --blockers <n> --head <SHA the reviewer named>` (add `--inline` for a Tier 1 inline pass). The gate counts cycles from these records; when it prints the Andon line, stop and escalate.
   - **Confirmed blockers:** fix in `procedures/07-build.md`, re-run `procedures/08-validate.md`, re-run `brief` (it re-pins and keeps your context), then re-run the reviewer.
   - **Nits:** Carry into the PR description, or fix or drop them under a `fix-or-drop` nit policy (`commit-conventions`, Project Overrides); do not block on them. If you fix a nit after the review, re-run `procedures/08-validate.md` so the stamp matches what you push, and list each post-review commit in the PR body as a delta (SHA + nit). Re-inspect only if that commit changes behavior beyond the nit.
6. **Advance:** When clean (inside `/factory`), check `"<gate>" next --root "<repo>"` and move to the step it names. When invoked standalone via `/inspect`, report findings and stop.
