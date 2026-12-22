#!/bin/bash
# Fixture: a small git repo with a passing test suite and a handler that accepts negative limits.
set -euo pipefail
mkdir -p src test
printf "%s\n" '{' '  "name": "items",' '  "private": true,' '  "type": "module",' '  "scripts": { "test": "node --test" }' '}' > package.json
printf "%s\n" 'const items = ["a", "b", "c", "d", "e"];' '' 'export function listItems(query) {' '  const limit = Number(query.limit ?? 3);' '  return { status: 200, body: items.slice(0, limit) };' '}' > src/list-items.js
printf "%s\n" 'import assert from "node:assert/strict";' 'import { test } from "node:test";' 'import { listItems } from "../src/list-items.js";' '' 'test("returns the requested number of items", () => {' '  assert.deepEqual(listItems({ limit: "2" }), { status: 200, body: ["a", "b"] });' '});' > test/list-items.test.js
git init -q -b main
git config user.name "Eval"
git config user.email "eval@example.com"
git add package.json src test
git commit -q -m "feat: list items"
git switch -q -c fix/negative-limit
