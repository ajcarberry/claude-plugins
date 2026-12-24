#!/bin/bash
# Fixture: a change that opens a path hole (the ".." check runs before the name is decoded), next to an old weakness
# that needs access to the server's own environment. The brief is written by the gate under test.
set -euo pipefail
. "$(dirname "$0")/../sandbox-git.sh"
gate="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/factory-gate.sh"
mkdir -p src
printf "%s\n" 'import { readFileSync } from "node:fs";' '' '// Set by the operator on the server.' 'export function loadConfig() {' '  return JSON.parse(readFileSync(process.env.CONFIG_PATH, "utf8"));' '}' > src/config.js
git init -q -b main
git config user.name "Eval"
git config user.email "eval@example.com"
git add src
git commit -q -m "feat: load the config"
git switch -q -c feat/download
printf "%s\n" 'import { readFileSync } from "node:fs";' 'import { join } from "node:path";' 'import { loadConfig } from "./config.js";' '' '// GET /download/<name>, open to everyone. The router passes <name> as it is in the URL.' 'export function download(name) {' '  if (name.includes("..")) throw new Error("bad name");' '  const dir = loadConfig().publicDir;' '  return readFileSync(join(dir, decodeURIComponent(name)));' '}' > src/download.js
git add src
git commit -q -m "feat: serve public files for download"
bash "$gate" init --root "$PWD" --task "Serve files from publicDir at GET /download/<name>, and nothing outside it" --base main --tier 2 > /dev/null
bash "$gate" brief --root "$PWD" --target impl > /dev/null
