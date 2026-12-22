# AGENTS.md

Repository guidance for coding agents working on the `factory` plugin repository.

## Project Overview

Single cross-harness Software Factory plugin (`plugins/factory/`) running from one directory across **Claude Code**, **OpenAI Codex**, **Google Antigravity**, and **Orca**.

- **Architecture:** 8 Active entrypoint skills (`factory`, `blueprint`, `validate`, `inspect`, `commit`, `ship`, `kaizen`, `upkeep`) + 2 Shared Passive standards (`commit-conventions`, `writing-docs`). Station procedures live in `plugins/factory/procedures/` and load lazily one step at a time.
- **Poka-Yoke enforcement:** `plugins/factory/scripts/factory-gate.sh` owns the `.factory/` traveler, content-addressed tree-hash validation stamp, monotonic stakes floor, persisted loop/push counters, and the `push`/`pr`/`merge` commands that check what they publish. Three thin harness shims (`claude-hook.sh`, `codex-hook.sh`, `agy-hook.sh`) add session context and the merge approval ask, and deny a raw pull request merge inside a work order; they do not police other raw `git`/`gh`.
- **Global baseline:** `global/AGENTS.md` + symlink installer `global/install.sh`.

## Authoring Rules

- Keep every `SKILL.md` <= 150 lines and compliant with `agentskills.io` (`name` matches directory name, crisp third-person `description`).
- Never put harness-specific syntax in `skills/`, `procedures/`, or `references/` (no `${CLAUDE_PLUGIN_ROOT}`, inline bash macros, hardcoded `Haiku`/`Sonnet`/`Opus`, `AskUserQuestion`, or shell heredocs `<<`).
- Keep Claude hooks at `.claude-plugin/hooks.json`, Codex hooks at `.codex-plugin/hooks.json`, and Antigravity hooks at root `hooks.json` so all three harnesses pass strict validation with zero warnings.
- Never print `FACTORY_SKIP_GATE` in hook error messages or match it in command strings.

## Validation Commands

Run all checks before committing changes to this repository:

```bash
bash plugins/factory/scripts/factory-gate.test.sh
bun scripts/validate-skills.ts
claude plugin validate --strict .
claude plugin validate --strict plugins/factory
agy plugin validate --strict plugins/factory
```
