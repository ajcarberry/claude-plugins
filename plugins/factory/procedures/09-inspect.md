# Procedure 09 — Inspect (Implementation QA Panel)

Run independent QA on the pinned, validated implementation commit before pushing or opening a PR. Follows `references/review-panel.md`.

## Steps

1. **Verify clean pinned commit:** Confirm `git status --porcelain` is empty and capture `HEAD` SHA and base SHA (`git merge-base <base> HEAD`).
2. **Run panel scaled by tier (`references/stakes.md`):**
   - **Tier 1 (`low`):** Quick inline pass over `git diff <base>...HEAD` against acceptance criteria.
   - **Tier 2–3 (`standard`):** 1 independent reviewer (different provider via Orca when `multi_provider` is enabled, else fresh-context subagent) inspecting the pinned commit.
   - **Tier 4 (`high`):** 2 parallel independent reviewers (correctness/spec lens + adversarial security/data lens). Use `--worktree new-child --setup skip` if reviewers execute tests; verify SHA and dependencies first.
   - **Consent:** `multi_provider: true` in the owner's factory config is the owner's consent to start the reviewer(s) and arbiter this tier calls for, including when the factory itself runs inside a delegated worker whose harness forbids unrequested helpers. Do not stop to ask. If a different-provider worker cannot be started there, use a fresh-context subagent without asking and record the fallback in provenance.
3. **Write pinned review brief to a non-tracked file** (never heredocs):
   - When an active `.factory/state.json` exists (already excluded via `info/exclude`), write `.factory/inspect-prompt.md`.
   - When running standalone `/inspect` without `.factory/`, write the brief to a temp/scratch file outside the repository so `git status` stays clean.
   - Provide the pin on its own lines (`Pinned HEAD: <sha>`, `Base: <ref>`), blueprint/brief path (if any), and `AGENTS.md` path.
   - Forbid file edits, staging, committing, skill invocation, and sub-dispatching.
   - Allow read-only validation by name: the project's stamped validate command, unit tests, linters, and type checks. Forbid commands that change live state (deploy, apply, migrate, publish, push), even when they share a CLI with validation. If validation writes untracked files, run the reviewer in `--worktree new-child` (`references/review-panel.md`).
   - Require every finding to cite verified file:line evidence after reading surrounding source code and passing the independent-reviewer noise filter.
4. **Post-worker cleanliness check:** After every `--worktree current` reviewer returns, verify `git status --porcelain` is empty and `HEAD` SHA is unchanged; halt immediately if the reviewer modified the tree.
5. **Resolve findings & record provenance (bounded <=2 cycles):**
   - Verify disputed claims directly against source/tests.
   - On Tier 2–3, if a `blocking` finding remains disputed after checking code, dispatch the **3rd provider** (if available) as arbiter on the pinned SHA + finding + rebuttal.
   - On Tier 4, never silently overrule a minority blocker — disclose verbatim with evidence and escalate if unresolved.
   - When attached to an active work order, record the verdict via `"<gate>" record-review --root "<repo>" --target impl --provider "<providers>" --verdict <clean|blocked> --blockers <n>`.
   - **Confirmed blockers:** Increment `review_cycles` (`"<gate>" advance --root "<repo>" --step build --bump review_cycles`), fix in `procedures/07-build.md`, re-run `procedures/08-validate.md`, and re-verify (max 2 cycles → Andon Cord).
   - **How cycles count:** Bump once per fix-and-re-review pass, not per finding or ruling. Arbitration is part of the pass that raised the dispute and never bumps on its own; an overruled blocker costs no cycle. A narrower case exposed by fixing the same finding stays in that finding's pass. The Andon Cord trips only when blockers remain after the second pass's re-review; a clean re-review proceeds even at `review_cycles: 2`.
   - **Re-review:** After committing a fix, run `"<gate>" repin-inspect --root "<repo>"` to move the `Pinned HEAD:` line to the new `HEAD` (the `Base:` line is untouched), then re-run the reviewer.
   - **Nits:** Carry into the PR description, or fix or drop them under a `fix-or-drop` nit policy (`commit-conventions`, Project Overrides); do not block on them. If you fix a nit after the review, re-run `procedures/08-validate.md` so the stamp matches what you push, and list each post-review commit in the PR body as a delta (SHA + nit). Re-inspect only if that commit changes behavior beyond the nit.
6. **Advance:** When clean (inside `/factory`), check `"<gate>" next --root "<repo>"` and move to `procedures/10-pack.md` (unless `local-only` mode). When invoked standalone via `/inspect`, report findings and stop.
