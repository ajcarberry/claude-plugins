#!/bin/bash
# Fixture: documentation rules live in a guide linked from AGENTS.md (imported by CLAUDE.md).
set -euo pipefail
mkdir -p docs/guides src
printf "%s\n" "@AGENTS.md" > CLAUDE.md
printf "%s\n" "# AGENTS.md" "" "## Layout" "" "- src/: application code" "- docs/: documentation" "" "## Further reading" "" "- [Maintaining documentation](docs/guides/maintaining-documentation.md)" > AGENTS.md
printf "%s\n" "# Maintaining documentation" "" "- Every new doc starts with a line \`Owner: <team>\` directly under the title; use \`Owner: platform\` when unsure." "- Headings use Title Case." > docs/guides/maintaining-documentation.md
