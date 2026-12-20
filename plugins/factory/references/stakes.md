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
- Between `standard` and `high`, a destructive or irreversible op is `high` when what it can delete or overwrite is not trivially recreated: production or shared data/infra, user data, secrets, published history (force-push, tag/release deletion), or anything without a tested backup. It stays `standard` only when its blast radius is provably limited to disposable state the change itself owns (a test fixture, a temp dir, a throwaway CI/test job, a local cache). If you cannot show that limit from the code, prefer `high`.
  - Example `standard`: a cleanup command that purges throwaway test jobs it created, scoped by a name/ID filter covered by a test.
  - Example `high`: the same purge with a filter that can also match real jobs, or that runs against a shared or production queue.

## Routing Matrix (Tiers 1–4)

| Tier | Profile | Planning | Redline | Tests & Build | Validate | Inspect | Ship |
|---|---|---|---|---|---|---|---|
| **1** | Trivial / `low` | Skip | Skip | Quick observable check, shown failing before the fix (RED per `test-first`) → `build` | Default / override | Inline pass | `auto_ship` (owned repo) |
| **2** | Scoped / `standard` | Skip (inline Done-When) | Skip | Failing test → `build` | Default / override | 1 independent reviewer | `auto_ship` (owned repo) |
| **3** | Complex / `standard` | `spike` (if unknowns) → `decision` (if arch fork) → `blueprint` | 1 reviewer | Contract + acceptance tests → `build` | Default / override | 1 independent reviewer | `auto_ship` (owned repo) |
| **4** | Any / `high` | `spike` → `decision` (if arch fork) → `blueprint` | 2-provider consensus | Contract + E2E tests → `build` | Override + live-surface exercise + backup | 2 parallel providers (isolated) | Human confirmation at `/ship` |

## Escalation Triggers (Andon Cord)

Pause for the user only when:
1. A genuine product/business ambiguity has no answer in the codebase or specs.
2. A circuit breaker trips (3 failed fix attempts on the same root cause, a 3rd rework or CI cycle would be needed (budget is 2 each), push budget exceeded, environment-flake re-run bound reached in `/validate`, or unresolved multi-provider deadlock).
3. Target repository is a third-party upstream fork not owned by the user/org.
4. Merging a `stakes: high` PR (always requires human confirmation).
