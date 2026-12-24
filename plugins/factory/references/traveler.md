# Traveler Schema (`.factory/`)

`.factory/` is the ephemeral shop-floor record for one work order. It is kept out of git via `$(git rev-parse --git-common-dir)/info/exclude` (never `.gitignore`).

```text
.factory/
├── state.json            # Deterministic traveler: task, tier, stakes_floor, route, counters, reviews
├── spec.md               # Blueprint / technical plan (Tier 3–4, or copied/linked from specs/)
├── log.md                # Append-only shift log (<=5 lines per entry; survives compaction)
├── redline-prompt.md     # Blueprint review brief (written by `factory-gate.sh brief`)
├── inspect-prompt.md     # Implementation review brief (written by `factory-gate.sh brief`)
├── validation-stamp      # "clean <tree-sha> <head-sha> <branch> <ISO-8601>", written only by `factory-gate.sh validate`
├── checks.json           # The checks `validate` runs, and their failures in a row, per branch
├── rethinks.json         # Answers before a third try, the user's decisions and confirmed replacements, per branch
└── packets/              # Optional parallel work-cell briefs (P1.md, P2.md, ...)
```

## Durability & Compaction

- `state.json` and `log.md` are the source of truth across sessions and compactions.
- `review_cycles` is derived from `reviews` by `record-review`: each blocked review followed by a later review of the same target is one cycle; the budget applies per target. `push_count` and `last_pushed` are written by `factory-gate.sh push` on each successful push, `pr_number` by `factory-gate.sh pr`, and `merge` (result, method, commit) by `factory-gate.sh merge`. `ci_cycles` and `flake_reruns` are incremented via `factory-gate.sh advance --bump <counter>`, which refuses past 2. Orders with `version` below 2 (written before `push` existed) skip its review check.
- Raw `git` and `gh` commands are not checked, only noticed, except that the hook denies a raw pull request merge while an order exists here. `status`, `next`, and session start print a `Note:` when `origin/<branch>` is at a commit the gate did not push (compared with `last_pushed`, or `origin_at_start` before the first push) or when `status` found an open PR of yours that the gate did not record (`unrecorded_pr`). `archive` notes a PR that merged without `factory-gate.sh merge`.
- `next` lists in `blocked_by` what the gate would refuse at the publishing step that is under way or next.
- `stakes_floor` is strictly monotonic (never downgraded).
- Once the PR is merged, `factory-gate.sh merge` runs `archive`, which writes a compact audit summary under `$(git rev-parse --git-common-dir)/factory-archive/`, then `clean`, which removes `.factory/`. `init` refuses while an order exists; `archive` and `clean` close one by hand.

## Configuration (`.agents/factory.json`)

Optional global (`~/.agents/factory.json`) and repo-local (`<repo>/.agents/factory.json`) config:

```json
{
  "auto_ship": true,
  "auto_ship_max_stakes": "standard",
  "multi_provider": false,
  "providers": ["claude", "codex", "antigravity"],
  "allowed_repos": [],
  "nit_policy": "carry",
  "shell_rules": []
}
```

Repo-local config can narrow permissions (e.g., `"auto_ship": false`, `"multi_provider": false`). `stakes: high` always requires human merge confirmation regardless of `auto_ship`. While either file is unreadable, `factory-gate.sh pr` refuses to open a pull request, merges ask for approval, and `status --json` names the file in `config_error`.

`nit_policy` and `shell_rules` are optional. The `commit-conventions` skill, Project Overrides, says what they mean and how sources combine.
