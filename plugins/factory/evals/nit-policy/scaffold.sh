#!/bin/bash
# Fixture: the repo factory config asks for nits to be fixed or dropped, never listed in the PR body.
set -euo pipefail
mkdir -p .agents
printf "%s\n" "{\"nit_policy\": \"fix-or-drop\"}" > .agents/factory.json
