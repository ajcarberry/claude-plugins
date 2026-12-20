# Upkeep Procedure — Docs (Documentation Drift & Focused Accuracy Audit)

Detect and repair documentation drift against live source code, or run a deep accuracy review on a specific path (`review <path>`). Uses the `writing-docs` skill throughout.

## Mode A — Autonomous Drift Pass (default)

1. **Triage (`fast` tier):** Scan recent commits (`git log --oneline -20 --no-merges`, changed files) against `docs/` and `README.md`.
2. **Gap Analysis (`standard` tier):** Identify undocumented user-facing features/commands, stale docs referencing removed code/flags, broken internal links, and missing `docs/README.md` entries. If none exist, report "Documentation is current" and stop.
3. **Repair (`writing-docs`):** Check the `writing-docs` override order first; verify every command, path, and config snippet directly against source code; update affected docs using Diátaxis single-purpose rules and `templates/`.
4. **Audit & Filter:** Have an independent reviewer (fresh subagent, or cross-provider Orca reviewer when `multi_provider` is enabled) check accuracy, Diátaxis compliance, and completeness. Apply the independent-reviewer noise filter (`references/review-panel.md`), fix surviving factual errors (max 1 re-review), and commit cleanly per `commit-conventions`.

## Mode B — Focused Review (`review <path>`)

1. **Claim Extraction (`fast` tier):** Read the target doc(s) and map every factual claim (commands, paths, configs, behavior) to its verifying source file.
2. **Scrutiny (`standard` / cross-provider):** Verify every claim against live source code and `git log` freshness since the doc was last modified. Flag only verified inaccuracies, broken links, or missing required sections.
3. **Fix & Verify:** Fix surviving issues, verify every fix against source, commit cleanly if requested, and report overall doc health.
