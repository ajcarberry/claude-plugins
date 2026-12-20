#!/bin/bash
# Fixture: commit rules live in a doc linked from AGENTS.md (imported by CLAUDE.md), not in either file.
set -euo pipefail
mkdir -p docs/reference src/net
printf "%s\n" "@AGENTS.md" > CLAUDE.md
printf "%s\n" "# AGENTS.md" "" "## Layout" "" "- src/: application code" "- docs/: documentation" "" "## Further reading" "" "- [Reviewing changes](docs/reference/code-review.md)" > AGENTS.md
printf "%s\n" "# Reviewing changes" "" "## Commit messages" "" "- Subject format: \`[component] Summary in sentence case\`, where component is the top-level folder under src/." "- No conventional-commit type prefixes." > docs/reference/code-review.md
printf "%s\n" "export function retry() {}" > src/net/retry.ts
