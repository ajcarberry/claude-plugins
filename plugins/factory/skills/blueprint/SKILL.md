---
name: blueprint
description: >-
  Run standalone upstream engineering design (spike, architectural decision/ADR,
  gated blueprint with machine-verifiable tolerances, and redline review panel)
  before writing any code.
disable-model-invocation: true
---

# Blueprint — Standalone Upstream Design

Run the factory's upstream design sequence without entering fabrication. Output is a reviewed blueprint in `specs/<slug>.md` (plus an ADR in `docs/decisions/` when an architectural fork is resolved).
Follow the shell rules in `commit-conventions` (Project Overrides) in every command you run.

## Workflow

1. **Discover (`spike`):** Read and execute [02-spike.md](../../procedures/02-spike.md) to ground the design in real files, constraints, and risks (skip wide scouts for small scopes; keep working tree clean).
2. **Decide (`decision` — when architectural options compete):** Read and execute [03-decision.md](../../procedures/03-decision.md) to evaluate competing approaches via Set-Based exploration and record an ADR in `docs/decisions/`.
3. **Author (`blueprint`):** Read and execute [04-blueprint.md](../../procedures/04-blueprint.md) using `specs/TEMPLATE.md` if present, else [templates/blueprint.md](../../templates/blueprint.md). Save to `specs/<slug>.md`.
   - For interactive standalone blueprinting, confirm Problem approval before drafting Proposal if requirements are still open.
4. **Redline (`redline`):** Read and execute [05-redline.md](../../procedures/05-redline.md) to stress-test the blueprint with an independent review panel (bounded <=2 revision cycles).
5. **Stop cleanly:** Report the blueprint path, stakes tier, objective count, and redline verdict. Do not write tests or production code — hand off to `/factory specs/<slug>.md` when ready to build.
