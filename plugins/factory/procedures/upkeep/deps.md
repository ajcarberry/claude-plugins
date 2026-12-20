# Upkeep Procedure — Deps (Dependencies, Deprecations & Config Hygiene)

Preventive maintenance for packages, lockfiles, deprecated APIs/SDKs, and environment configuration.

## Steps

1. **Inventory:** Detect package managers (`package.json`, `go.mod`, `pyproject.toml`, `Cargo.toml`, etc.) and config/env templates (`.env.example`, CI action versions).
2. **Audit (read-only first):**
   - Run the ecosystem's native audit/outdated checks (e.g., `npm audit`, `bun outdated`, `go list -m -u`, `pip-audit`, `cargo audit`) if installed.
   - Identify: unused dependencies declared in manifests, known security advisories, minor/patch updates, deprecated APIs/SDK calls in source, and env vars documented in `.env.example` that are never read (or read in code but undocumented).
3. **Apply Safe Updates Only:**
   - Apply non-breaking security/patch/minor updates, unused dependency removals, and `.env.example` syncs directly.
   - **Flag breaking major version upgrades** in the report with migration impact — do not apply breaking majors without explicit approval.
4. **Verify & Package:**
   - Run full build + test suite fresh after dependency changes.
   - Commit cleanly per `commit-conventions` (`git commit -F <file>`). Never push unasked.
5. **Report:** List updated/removed packages, verified test output, and flagged major upgrades or advisories requiring human review.
