# Complexity, Stakes & Dynamic Routing Rubric

Classify every work order once at `/order` and persist it in `.factory/state.json`.
Stakes are monotonic: any station may raise stakes mid-flight if hidden risk emerges,
never downgrade below `stakes_floor`.

## Stakes Tiers

| Stakes | Scope |
|---|---|
| `low` | Docs, comments, cosmetic UI, formatting, isolated test/tooling tweaks |
| `standard` | Normal bug fixes, scoped features, internal refactors |
| `high` | Auth, permissions, payments, secrets, schema/data migrations, prod infra, destructive or irreversible ops, security-sensitive boundaries, very large cross-cutting rewrites |

Rules:
- Anything on the `high` list is `high` regardless of diff size (a 1-line auth edit is `high`).
- Mixed changes inherit the tier of their riskiest surface.
- Between `low` and `standard`, prefer `low`.

## Routing Matrix (Tiers 1–4)

| Tier | Profile | Planning | Redline | Tests & Build | Validate | Inspect | Ship |
|---|---|---|---|---|---|---|---|
| **1** | Trivial / `low` | Skip | Skip | Quick observable check → `build` | Default / override | Inline pass | `auto_ship` (owned repo) |
| **2** | Scoped / `standard` | Skip (inline Done-When) | Skip | Failing test → `build` | Default / override | 1 independent reviewer | `auto_ship` (owned repo) |
| **3** | Complex / `standard` | `spike` (if unknowns) → `decision` (if arch fork) → `blueprint` | 1 reviewer | Contract + acceptance tests → `build` | Default / override | 1 independent reviewer | `auto_ship` (owned repo) |
| **4** | Any / `high` | `spike` → `decision` (if arch fork) → `blueprint` | 2-provider consensus | Contract + E2E tests → `build` | Override + live-surface exercise + backup | 2 parallel providers (isolated) | Human confirmation at `/ship` |

## Escalation Triggers (Andon Cord)

Pause for the user only when:
1. A genuine product/business ambiguity has no answer in the codebase or specs.
2. A circuit breaker trips (3 failed fix attempts on the same root cause, a 3rd rework or CI cycle would be needed (budget is 2 each), push budget exceeded, environment-flake re-run bound reached in `/validate`, or unresolved multi-provider deadlock).
3. Target repository is a third-party upstream fork not owned by the user/org.
4. Merging a `stakes: high` PR (always requires human confirmation).
