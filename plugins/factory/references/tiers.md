# Capability & Effort Tiers

Do not hardcode provider model IDs in skills or procedures. Express delegation depth using three portable capability tiers, mapped dynamically per harness (or via `orca agent models` when dispatching Orca workers):

| Tier | Work Profile | Claude Code | OpenAI Codex | Antigravity |
|---|---|---|---|---|
| **`fast`** | Partitioned codebase scouts (`/spike`), mechanical edits, diff inventory, Set-Based option wave generators (`/decision`) | Lightweight model / `low` effort | Fast/mini model / `low` effort | Lightweight model (`flash` / fast tier) / `low` effort |
| **`standard`** | Scoped implementation cells (`/build`), doc writing (`/upkeep docs`), routine QA | Primary coding model / `medium` effort | Primary Codex model / `medium` effort | Primary coding model / `medium` effort |
| **`deep`** | Architecture synthesis (`/decision`), complex blueprints, high-stakes `/redline` & `/inspect`, 3-strikes debugging recovery | Frontier reasoning model / `high`–`xhigh` effort | Frontier reasoning model / `high`–`xhigh` effort | Frontier reasoning model / `high`–`xhigh` effort |

## Rules

- Turn count beats token price: never force a `fast` model through 5 failed turns on work a `deep` model solves cleanly in 1.
- Fast models **scout and propose** (capped at ≤15-line briefs); a `deep` model **verifies, synthesizes, and decides**.
- Parallel work-cell orchestration is reserved for genuinely independent, decoupled workstreams (e.g., 3+ separable modules with clean contracts). Default to direct in-session execution for cohesive changes.
