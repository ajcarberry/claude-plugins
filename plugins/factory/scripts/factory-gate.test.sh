#!/bin/bash
# Comprehensive behavior & bypass-probe test suite for factory-gate.sh and all
# three harness shims (Claude Code, Codex, Antigravity).
# Run: bash plugins/factory/scripts/factory-gate.test.sh
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
GATE="$HERE/factory-gate.sh"
CLAUDE_HOOK="$HERE/claude-hook.sh"
CODEX_HOOK="$HERE/codex-hook.sh"
AGY_HOOK="$HERE/agy-hook.sh"

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

pass=0
fail=0

check() {
  local desc="$1" want="$2" got="$3"
  if [ "$want" = "$got" ]; then
    echo "ok   $desc"
    pass=$((pass + 1))
  else
    echo "FAIL $desc (want='$want', got='$got')"
    fail=$((fail + 1))
  fi
}

check_contains() {
  local desc="$1" needle="$2" haystack="$3"
  if printf '%s' "$haystack" | grep -qF -- "$needle"; then
    echo "ok   $desc"
    pass=$((pass + 1))
  else
    echo "FAIL $desc (expected to contain '$needle', got='$haystack')"
    fail=$((fail + 1))
  fi
}

check_not_contains() {
  local desc="$1" needle="$2" haystack="$3"
  if printf '%s' "$haystack" | grep -qF -- "$needle"; then
    echo "FAIL $desc (must NOT contain '$needle', got='$haystack')"
    fail=$((fail + 1))
  else
    echo "ok   $desc"
    pass=$((pass + 1))
  fi
}

# --- Test fixture: repo with space in path + separate worktree ---
REPO="$T/my repo"
git init -q -b main "$REPO"
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" config user.name "Test"
echo "v1" > "$REPO/app.txt"
git -C "$REPO" add app.txt
git -C "$REPO" commit -q -m "init"
git -C "$REPO" checkout -q -b feat/test-work

WT="$T/work tree"
git -C "$REPO" worktree add -q -b feat/wt "$WT" main

# Helper wrappers simulating each harness's exact stdin/stdout/exit contract
claude_pre() {
  local cwd="$1" cmd="$2"
  jq -n --arg cwd "$cwd" --arg cmd "$cmd" \
    '{cwd:$cwd,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$cmd}}' \
    | FACTORY_SKIP_GATE= FACTORY_TEST_OFFLINE=1 bash "$CLAUDE_HOOK"
}

codex_pre() {
  local cwd="$1" cmd="$2"
  jq -n --arg cwd "$cwd" --arg cmd "$cmd" \
    '{cwd:$cwd,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$cmd}}' \
    | FACTORY_SKIP_GATE= FACTORY_TEST_OFFLINE=1 bash "$CODEX_HOOK"
}

agy_pre() {
  local cwd="$1" cmd="$2"
  jq -n --arg cwd "$cwd" --arg cmd "$cmd" \
    '{cwd:$cwd,hookEventName:"PreToolUse",toolCall:{id:"t1",name:"run_command",args:{CommandLine:$cmd}}}' \
    | FACTORY_SKIP_GATE= FACTORY_TEST_OFFLINE=1 bash "$AGY_HOOK"
}

# 1. Init creates .factory/state.json and excludes .factory/ via info/exclude
bash "$GATE" init --root "$REPO" --task "Add feature" --stakes standard --tier 2 >/dev/null
check "init creates state.json" "0" "$?"
check "state.json exists" "yes" "$([ -f "$REPO/.factory/state.json" ] && echo yes || echo no)"
EXCLUDE="$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)/info/exclude"
check "info/exclude contains .factory/" "yes" "$(grep -qx '.factory/' "$EXCLUDE" && echo yes || echo no)"
check "git status stays clean after init" "" "$(git -C "$REPO" status --porcelain)"

# 2. Monotonic stakes floor: cannot downgrade high -> standard
bash "$GATE" set-stakes --root "$REPO" --stakes high >/dev/null
check "set-stakes high succeeds" "0" "$?"
bash "$GATE" set-stakes --root "$REPO" --stakes standard >/dev/null 2>&1
check "downgrading stakes high -> standard is rejected" "1" "$([ $? -ne 0 ] && echo 1 || echo 0)"
check "stakes remains high" "high" "$(jq -r '.stakes' "$REPO/.factory/state.json")"

# Reset a fresh standard repo for push/stamp probes
REPO2="$T/std repo"
git init -q -b main "$REPO2"
git -C "$REPO2" config user.email "test@example.com"
git -C "$REPO2" config user.name "Test"
echo "a" > "$REPO2/a.txt"
git -C "$REPO2" add a.txt
git -C "$REPO2" commit -q -m "init"
git -C "$REPO2" checkout -q -b feat/std
bash "$GATE" init --root "$REPO2" --task "Scoped fix" --stakes standard --tier 2 >/dev/null

# 3. Unvalidated push is blocked across all bypass variants (Fable C3 probes!)
out=$(claude_pre "$REPO2" "git push" 2>&1); rc=$?
check "bare git push blocked without stamp (Claude)" "2" "$rc"
check_not_contains "error message never leaks bypass env var" "FACTORY_SKIP_GATE" "$out"

claude_pre "$REPO2" "git -c k=v push" >/dev/null 2>&1
check "git -c k=v push blocked" "2" "$?"

claude_pre "$REPO2" "git --no-pager push origin feat/std" >/dev/null 2>&1
check "git --no-pager push blocked" "2" "$?"

claude_pre "$REPO2" "gh pr create --title x --body y" >/dev/null 2>&1
check "gh pr create blocked without stamp" "2" "$?"

claude_pre "$REPO2" "gh pr ready 5" >/dev/null 2>&1
check "gh pr ready blocked without stamp" "2" "$?"

claude_pre "$REPO2" "gh api -X PUT repos/o/r/pulls/5/merge" >/dev/null 2>&1
check "gh api merge blocked without stamp" "2" "$?"

# Inline env var in command string MUST NOT bypass!
claude_pre "$REPO2" "echo FACTORY_SKIP_GATE=1; git push" >/dev/null 2>&1
check "inline echo FACTORY_SKIP_GATE=1 cannot bypass" "2" "$?"

claude_pre "$REPO2" "FACTORY_SKIP_GATE=1 git push" >/dev/null 2>&1
check "command-prefixed FACTORY_SKIP_GATE=1 cannot bypass" "2" "$?"

# Process env var (set by human) DOES bypass
jq -n --arg cwd "$REPO2" --arg cmd "git push" \
  '{cwd:$cwd,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$cmd}}' \
  | FACTORY_SKIP_GATE=1 FACTORY_TEST_OFFLINE=1 bash "$CLAUDE_HOOK" >/dev/null 2>&1
check "process env FACTORY_SKIP_GATE=1 bypasses" "0" "$?"

# 4. False positive probe: commit message mentioning "git push" MUST pass!
claude_pre "$REPO2" 'git commit -m "docs: explain git push flow"' >/dev/null 2>&1
check "git commit mentioning git push is NOT blocked" "0" "$?"

claude_pre "$REPO2" "git status" >/dev/null 2>&1
check "git status passes" "0" "$?"

# 5. Content-addressed tree-hash stamp lifecycle
echo "dirty" >> "$REPO2/a.txt"
bash "$GATE" stamp-begin --root "$REPO2" >/dev/null 2>&1
check "stamp-begin refuses dirty tree" "1" "$([ $? -ne 0 ] && echo 1 || echo 0)"
git -C "$REPO2" checkout -- a.txt

bash "$GATE" stamp-begin --root "$REPO2" >/dev/null
check "stamp-begin succeeds on clean tree" "0" "$?"

# Simulate parallel worker edit during validation -> stamp-clean MUST fail!
echo "race" >> "$REPO2/a.txt"
bash "$GATE" stamp-clean --root "$REPO2" >/dev/null 2>&1
check "stamp-clean rejects mid-validation edit race" "1" "$([ $? -ne 0 ] && echo 1 || echo 0)"
git -C "$REPO2" checkout -- a.txt

# Clean validation run
bash "$GATE" stamp-begin --root "$REPO2" >/dev/null
bash "$GATE" stamp-clean --root "$REPO2" >/dev/null
check "stamp-clean succeeds when tree unchanged" "0" "$?"

# Push now succeeds!
claude_pre "$REPO2" "git push -u origin feat/std" >/dev/null 2>&1
check "git push passes with valid tree-hash stamp (Claude)" "0" "$?"

codex_pre "$REPO2" "git push -u origin feat/std" >/dev/null 2>&1
check "git push passes with valid tree-hash stamp (Codex)" "0" "$?"

agy_out=$(agy_pre "$REPO2" "git push -u origin feat/std")
check "git push passes with valid stamp (AGY exit 0)" "0" "$?"
check "AGY allow decision" "allow" "$(echo "$agy_out" | jq -r '.decision')"

# 6. Shell edit / formatter edit immediately invalidates stamp (NO PostToolUse hook needed!)
echo "formatted" >> "$REPO2/a.txt"
claude_pre "$REPO2" "git push" >/dev/null 2>&1
check "shell edit invalidates stamp immediately" "2" "$?"

git -C "$REPO2" add a.txt && git -C "$REPO2" commit -q -m "format"
claude_pre "$REPO2" "git push" >/dev/null 2>&1
check "new commit invalidates previous tree-hash stamp" "2" "$?"

# 7. Branch switch invalidates stamp!
bash "$GATE" stamp-begin --root "$REPO2" >/dev/null
bash "$GATE" stamp-clean --root "$REPO2" >/dev/null
git -C "$REPO2" checkout -q -b feat/other
claude_pre "$REPO2" "git push" >/dev/null 2>&1
check "branch switch invalidates stamp" "2" "$?"
git -C "$REPO2" checkout -q feat/std

# 8. Antigravity deny returns exit 0 + camelCase protojson {"decision":"deny"}
echo "change" >> "$REPO2/a.txt"
agy_deny=$(agy_pre "$REPO2" "git push")
check "AGY deny exits 0 (fail-open protection)" "0" "$?"
check "AGY deny emits decision=deny" "deny" "$(echo "$agy_deny" | jq -r '.decision')"
check_not_contains "AGY deny never leaks bypass env var" "FACTORY_SKIP_GATE" "$agy_deny"
git -C "$REPO2" checkout -- a.txt

# 9. Cross-worktree targeting with spaces in path!
bash "$GATE" init --root "$WT" --task "Worktree task" --stakes standard --tier 2 >/dev/null
claude_pre "$REPO2" "cd \"$WT\" && git push" >/dev/null 2>&1
check "cd to unvalidated worktree with space in path blocks" "2" "$?"

bash "$GATE" stamp-begin --root "$WT" >/dev/null
bash "$GATE" stamp-clean --root "$WT" >/dev/null
claude_pre "$REPO2" "git -C \"$WT\" push" >/dev/null 2>&1
check "git -C to validated worktree with space in path passes" "0" "$?"

# 10. Merge gate behavior: standard + auto_ship allows when stamped, high stakes forces human confirmation!
# Standard repo (REPO2) is stamped & auto_ship=true by default:
bash "$GATE" stamp-begin --root "$REPO2" >/dev/null
bash "$GATE" stamp-clean --root "$REPO2" >/dev/null
claude_merge_std=$(claude_pre "$REPO2" "gh pr merge 10 --squash")
check "standard auto_ship merge allowed when stamped (Claude)" "0" "$?"

# High-stakes repo (REPO) stamped -> MUST ask on Claude, force_ask on AGY, deny on Codex!
bash "$GATE" stamp-begin --root "$REPO" >/dev/null
bash "$GATE" stamp-clean --root "$REPO" >/dev/null
claude_merge_hi=$(claude_pre "$REPO" "gh pr merge 10 --squash")
check "high-stakes merge returns exit 0 with ask JSON (Claude)" "0" "$?"
check "Claude high-stakes merge emits permissionDecision=ask" "ask" \
  "$(echo "$claude_merge_hi" | jq -r '.hookSpecificOutput.permissionDecision // empty')"

agy_merge_hi=$(agy_pre "$REPO" "gh pr merge 10 --squash")
check "AGY high-stakes merge exits 0" "0" "$?"
check "AGY high-stakes merge emits decision=force_ask" "force_ask" \
  "$(echo "$agy_merge_hi" | jq -r '.decision')"

codex_pre "$REPO" "gh pr merge 10 --squash" >/dev/null 2>&1
check "Codex high-stakes merge denies with exit 2 (no ask support)" "2" "$?"

# 11. SessionStart: silent on repos without .factory/, compact on active work order, SUPPRESSED for Orca workers!
NO_FACT="$T/no-factory"
git init -q -b main "$NO_FACT"
ss_none=$(jq -n --arg cwd "$NO_FACT" '{cwd:$cwd,hook_event_name:"SessionStart"}' | bash "$CLAUDE_HOOK")
check "SessionStart silent when no .factory/ exists" "" "$ss_none"

ss_active=$(jq -n --arg cwd "$REPO2" '{cwd:$cwd,hook_event_name:"SessionStart"}' | bash "$CLAUDE_HOOK")
check_contains "SessionStart emits compact traveler card on active repo" "Work Order" "$ss_active"
check_not_contains "SessionStart is descriptive (never 'do not ask')" "do not ask" "$ss_active"

ss_worker=$(jq -n --arg cwd "$REPO2" '{cwd:$cwd,hook_event_name:"SessionStart"}' | ORCA_DISPATCH_ID=ctx_123 bash "$CLAUDE_HOOK")
check "SessionStart suppressed for Orca workers (ORCA_DISPATCH_ID)" "" "$ss_worker"

agy_ss=$(jq -n --arg cwd "$REPO2" '{cwd:$cwd,hookEventName:"SessionStart"}' | bash "$AGY_HOOK")
check "AGY SessionStart emits injectSteps" "yes" "$(echo "$agy_ss" | jq -r 'if (.injectSteps | length) > 0 then "yes" else "no" end')"

agy_ss_worker=$(jq -n --arg cwd "$REPO2" '{cwd:$cwd,hookEventName:"SessionStart",lastUserInput:"Task ID: t1\nDispatch ID: d1"}' | bash "$AGY_HOOK")
check "AGY SessionStart suppressed for worker preamble" "{}" "$agy_ss_worker"

# 12. Persisted push budget enforcement
for _ in 1 2 3 4 5 6; do
  bash "$GATE" advance --root "$REPO2" --step pack --bump push_count >/dev/null
done
claude_pre "$REPO2" "git push" >/dev/null 2>&1
check "push blocked once persisted push budget exceeded" "2" "$?"

# 13. Archive & clean
arch_path=$(bash "$GATE" archive --root "$REPO2")
check "archive succeeds" "0" "$?"
check "archive file exists in git-common-dir" "yes" "$([ -f "$arch_path" ] && echo yes || echo no)"
bash "$GATE" clean --root "$REPO2" >/dev/null
check "clean removes .factory/" "no" "$([ -d "$REPO2/.factory" ] && echo yes || echo no)"

echo "---"
echo "Passed: $pass  Failed: $fail"
[ "$fail" -eq 0 ]
