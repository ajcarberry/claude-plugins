---
name: writing-docs
description: >-
  Use when writing or updating documentation (tutorials, how-to guides, reference
  docs, ADRs), checking whether a code change requires doc updates, or applying
  a project documentation style guide or Diataxis structure.
---

# Writing Docs — Types, Style & Project Override

## Override Convention (Check First)

The project's own style supersedes defaults here. Check in order:

1. Project skill named `writing-docs` (`.agents/skills/writing-docs/` or `.claude/skills/writing-docs/`)
2. `docs/STYLE.md` in the repository root
3. Documentation rules in `AGENTS.md` / `CLAUDE.md` (root and the directories you edit), including files they import (`@path`) or link to for documentation, docs, or style (e.g. `docs/guides/maintaining-documentation.md`) — open those files and read them

If any exists, **defer to it entirely** for style and formatting — use this skill only for Diátaxis type selection below.

## Pick One Type (Diátaxis)

Every document serves exactly one purpose — see [references/diataxis.md](references/diataxis.md):

- **Tutorial** (`docs/tutorials/`) — learning-oriented, verified step by step
- **How-to** (`docs/guides/`) — task-oriented, prerequisites and troubleshooting
- **Reference** (`docs/reference/`) — factual specifications, tables, commands
- **ADR** (`docs/decisions/`) — architectural decision with options and consequences

Templates live in `../../templates/`. A doc trying to serve two purposes becomes two docs.

## Default Style

Full rules in [references/style-guide.md](references/style-guide.md). Non-negotiables:
- Verify every command, file path, flag, and config snippet against live source code before writing it.
- Use active voice, concise sentences, and zero marketing language.
- Index new docs in `docs/README.md` when one exists.

## When Invoked During a Build

Scope strictly to the change: did user-facing behavior, commands, config, or APIs change? If yes, update the affected docs (or flag the gap). If internal-only (refactors, tests, tooling), "nothing to update" is the right outcome — do not invent doc churn.
