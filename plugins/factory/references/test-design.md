# Test Design — Specification-Grade Checks

Tests serve three purposes in priority order: **specification** (define the contract), **confidence** (prove behavior works), and **documentation** (show usage).

## Core Practices

1. **Match the codebase:** Inspect existing tests and helpers before adding new patterns or dependencies.
2. **Black-box by default:** Assert on public APIs, CLI exit codes/stdout/stderr, HTTP status/bodies, or persisted files — not private helpers or mock call counts.
3. **Table-driven for multi-case logic:** Group related scenarios with clear case names; skip tables for single-case or complex per-case setup.
4. **Mock only at true external boundaries:** Use real temp directories for filesystem logic and real internal modules; inject narrow boundary fakes only for external network services or unavailable binaries, supplemented by skippable E2E checks.
5. **No timing sleeps:** Replace `sleep N` with bounded condition polling (`eventually`, `waitFor`, or `timeout` + health check).
6. **Non-suite surfaces still have checks:** For config, routes, UI, or docs without a unit-test harness, define a concrete failing-then-passing command (e.g., HTTP probe, CLI flag output, rendered browser screenshot, or link check).

## Anti-Patterns to Reject

- Asserting mock behavior instead of real outcomes
- Weakening an existing assertion to make broken code pass
- Copy-pasting setup across 3+ tests instead of extracting a helper
- Chasing line-coverage percentages over edge cases and error paths
- Non-deterministic inputs (wall clock, random ports without binding, shared global state)
