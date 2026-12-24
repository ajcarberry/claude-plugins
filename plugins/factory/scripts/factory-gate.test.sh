#!/bin/bash
# Behavior test suite for factory-gate.sh and all
# three harness shims (Claude Code, Codex, Antigravity).
# Run: bash plugins/factory/scripts/factory-gate.test.sh
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
GATE="$HERE/factory-gate.sh"
CLAUDE_HOOK="$HERE/claude-hook.sh"
CODEX_HOOK="$HERE/codex-hook.sh"
AGY_HOOK="$HERE/agy-hook.sh"
# Set in a dispatched worker's shell, these would silence the SessionStart tests.
unset FACTORY_SUPPRESS_SESSION_START ORCA_DISPATCH_ID ORCA_TASK_ID ORCA_WORKER_ID ORCA_AGENT_WORKER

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

# Runs command $2 from directory $1 through all three hooks and prints "<Claude> <Antigravity> <Codex exit code>".
hooks() {
  local claude
  { claude_pre "$1" "$2" 2>/dev/null > "$T/claude.out"; echo $? > "$T/claude.rc"; } &
  agy_pre "$1" "$2" 2>/dev/null > "$T/agy.out" &
  { codex_pre "$1" "$2" >/dev/null 2>&1; echo $? > "$T/codex.out"; } &
  wait
  claude=$(jq -r '.hookSpecificOutput.permissionDecision // empty' "$T/claude.out")
  [ "$(cat "$T/claude.rc")" = "0" ] || claude="exit$(cat "$T/claude.rc")"
  echo "${claude:-allow} $(jq -r '.decision' "$T/agy.out") $(cat "$T/codex.out")"
}
stamp() { bash "$GATE" validate --root "$1" --check true >/dev/null; }
# Writes a valid file of one blocker named $1 (default: a new name each time) and prints its path.
findings() {
  echo x >> "$T/points"
  jq -n --arg p "${1:-point $(wc -l < "$T/points" | tr -d ' ')}" \
    '[{point: $p, where: "a.txt:1", failure: "wrong total", trigger: "an empty cart", cause: "the new branch skips it", uncovered: "no test has an empty cart"}]' > "$T/findings.json"
  echo "$T/findings.json"
}
fresh() { FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$1" --json | jq -r '.stamp_fresh'; }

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

# 3. Raw git and gh commands are not policed, even with an order that has no stamp: push and pr check them
for c in "git push" "git -c k=v push" "gh pr create --title x --body y" "gh pr create --help" "gh pr ready 5" \
  'git commit -m "docs: explain git push flow"' "git status"; do
  check "the hook leaves '$c' alone" "allow allow 0" "$(hooks "$REPO2" "$c")"
done

# 4. The approval ask cannot be switched off from the command string, and never names the switch
check "a command-prefixed FACTORY_SKIP_GATE=1 does not skip the ask" "ask force_ask 2" \
  "$(hooks "$REPO2" "FACTORY_SKIP_GATE=1 \"$GATE\" merge --root \"$REPO\"")"
out=$(codex_pre "$REPO2" "\"$GATE\" merge --root \"$REPO\"" 2>&1)
check_not_contains "the ask never leaks the bypass env var" "FACTORY_SKIP_GATE" "$out"
jq -n --arg cwd "$REPO2" --arg cmd "\"$GATE\" merge --root \"$REPO\"" '{cwd:$cwd,tool_input:{command:$cmd}}' \
  | FACTORY_SKIP_GATE=1 bash "$CODEX_HOOK" >/dev/null 2>&1
check "process env FACTORY_SKIP_GATE=1 (set by a person) skips it" "0" "$?"

# 5. validate runs the checks itself: only a run in which all of them exit 0 on an unchanged tree leaves a stamp
val() { bash "$GATE" validate --root "$REPO2" "$@" 2>&1; }
rethink2() { # <about> <next> [more args...]
  local about="$1" next="$2"; shift 2
  bash "$GATE" rethink --root "$REPO2" --about "$about" --need 'is the input valid' --assumes 'one process, which is wrong' --direct 'ask the database' --next "$next" "$@" 2>&1
}
user2() { bash "$GATE" rethink --root "$REPO2" --about "$1" --next "$2" --user "$3" 2>&1; }
unstamped() { # <description> <text the refusal must contain> <validate args...>
  local desc="$1" needle="$2" out rc; shift 2
  out=$(val "$@"); rc=$?
  check "no stamp: $desc" "1 false" "$rc $(fresh "$REPO2")"
  check_contains "the refusal says why: $desc" "$needle" "$out"
}
echo "dirty" >> "$REPO2/a.txt"
unstamped "a dirty tree" "not clean" --check true
git -C "$REPO2" checkout -- a.txt
unstamped "no check at all" "no check was given"

# 5a. The old mistake: checks and stamp in one shell chain, and one part fails
val --check true --check 'test -f missing.txt' --check 'echo last' >/dev/null
check "a failed check in the middle of a chain leaves no stamp" "false" "$(fresh "$REPO2")"
unstamped "the failed check is left out of the next call" "failed: 'test -f missing.txt'" --check true
user2 'test -f missing.txt' drop 'yes, drop it' >/dev/null
unstamped "the failed check is hidden behind a pipe" "failed: 'false | cat'" --drop 'test -f missing.txt' --check 'false | cat'
unstamped "a dropped check that was never given" "no check 'nope' to drop" --drop nope
unstamped "a check dropped without the user, after one failure" "an agent does not remove a check on its own" --drop 'false | cat'
user2 'false | cat' drop 'drop it' >/dev/null; val --drop 'false | cat' >/dev/null
check "dropping the wrong check lets the others stamp" "0 true" "$? $(fresh "$REPO2")"
for c in '' ' ' 'false; true' 'false || true' 'false & wait' $'false\ntrue' 'false && true; true'; do
  unstamped "a check whose exit code can hide a failure: $c" "joins commands" --check "$c"
done
unstamped "an unknown argument" "unknown argument '--chekc'" --chekc true
val --check "test \"a;b\" = 'a;b' && echo '|| &' 2>&1 | grep -q '&'" >/dev/null
check "quoted separators, redirects, && and | are allowed" "0 true" "$? $(fresh "$REPO2")"
unstamped "a command that does not exist" "failed: 'no-such-command-here'" --check no-such-command-here
rm -f "$REPO2/.factory/checks.json"
unstamped "a check that changes the tree" "changed during validation" --check 'echo race >> a.txt'
git -C "$REPO2" checkout -- a.txt
rm -f "$REPO2/.factory/checks.json"

# 5b. Parallel parts: each exit code counts, and the parts overlap (each waits for the other's file)
meet() { printf 'touch "%s" && timeout_at=$((SECONDS + 20)) && until test -f "%s" || test $SECONDS -gt $timeout_at\ndo sleep 0.1\ndone\ntest -f "%s"\n' "$T/$1" "$T/$2" "$T/$2" > "$T/meet-$1.sh"; }
meet p1 p2; meet p2 p1
val --parallel --check "bash '$T/meet-p1.sh'" --check "bash '$T/meet-p2.sh'" >/dev/null
check "parallel checks run at the same time and stamp" "0 true" "$? $(fresh "$REPO2")"
unstamped "one parallel part fails" "failed: 'false'" --parallel --check false
rm -f "$REPO2/.factory/checks.json"

# 5c. Two calls at once: neither can stamp for checks the other ran
printf 'touch "%s"\nuntil test -f "%s"; do sleep 0.1; done\n' "$T/first-up" "$T/first-go" > "$T/hold.sh"
val --check "bash '$T/hold.sh'" > "$T/first.out" & first=$!
for _ in $(seq 100); do [ -f "$T/first-up" ] && break; sleep 0.1; done
unstamped "a second validation during the first" "still running" --check true
touch "$T/first-go"
wait "$first"
check "no stamp from the first one either" "1 false" "$? $(fresh "$REPO2")"
check_contains "the first one says why" "another validation" "$(cat "$T/first.out")"
val >/dev/null
check "a later call runs the remembered checks and stamps" "0 true" "$? $(fresh "$REPO2")"
echo "999999 interrupted" > "$REPO2/.factory/validation-pending"
val >/dev/null
check "what an interrupted run left behind does not block the next" "0 true" "$? $(fresh "$REPO2")"

# 5f. The checks of a branch survive work on another one
val --check false >/dev/null
git -C "$REPO2" checkout -q -b feat/detour
val --check true >/dev/null
check "a branch has its own checks" "0 true" "$? $(fresh "$REPO2")"
git -C "$REPO2" checkout -q feat/std
unstamped "a failed check left out after a detour to another branch" "failed: 'false'" --check true
unstamped "a third try after a detour" "has failed twice in a row"
rm -f "$REPO2/.factory/checks.json"

# 5e. The old mistake: trying again and again to pass a check that cannot pass. The third try needs answers first
val --check true --check false >/dev/null
unstamped "a second failed try still runs" "failed: 'false'"
unstamped "a third try" "has failed twice in a row"
unstamped "dropping it unanswered" "has failed twice in a row" --drop false
check "the refused try ran nothing" "2" "$(jq '.["feat/std"].failed["false"]' "$REPO2/.factory/checks.json")"
for q in need assumes direct; do
  set -- --need a --assumes b --direct c --next fix
  out=$(bash "$GATE" rethink --root "$REPO2" --about false "$@" "--$q" ' ' 2>&1); rc=$?
  check "an empty answer to '$q' is refused" "1 Factory: an answer is missing" "$rc ${out%% (*}"
done
out=$(rethink2 false drop); rc=$?
check "an agent that drops on its own is refused" "1" "$rc"
check_contains "and told that the user decides" "only the user decides that" "$out"
check "the refusal leaves no record" "no" "$([ -f "$REPO2/.factory/rethinks.json" ] && grep -q '"false"' "$REPO2/.factory/rethinks.json" && echo yes || echo no)"
rethink2 false fix >/dev/null
check_contains "the answers are in the log" "rethink false: fix. We need to know: is the input valid; the check assumes: one process, which is wrong; most direct: ask the database" "$(cat "$REPO2/.factory/log.md")"
unstamped "the answered third try runs" "failed: 'false'"
unstamped "a fourth try needs answers again" "has failed twice in a row"

# 5g. Asking holds this check only: the others run, but nothing is stamped until the user's words are recorded
check_contains "a question without a recommendation is refused" "--recommend" "$(rethink2 false ask)"
rethink2 false ask --recommend 'drop it' >/dev/null
out=$(val --check 'echo other-check-ran')
check_contains "the other checks still run" "other-check-ran" "$out"
check_not_contains "the check that waits does not" "== false" "$out"
unstamped "a check waits for the user" "waits for an answer: 'false'"
unstamped "a check that waits is dropped" "an agent does not remove a check on its own" --drop false
unstamped "a new failure next to the one that waits" "failed: 'test -f other'" --check 'test -f other'
user2 'test -f other' drop 'ok' >/dev/null; val --drop 'test -f other' >/dev/null
check_contains "the agent cannot end the wait itself" "waits for the user" "$(rethink2 false fix)"
check_contains "nor by proposing something else" "waits for the user" "$(rethink2 false replace --with true --proof x)"
check_contains "the user's words cannot be empty" "in their words" "$(user2 false drop ' ')"
user2 false fix 'keep it and try once more' >/dev/null
unstamped "the user keeps it, so it cannot be dropped" "an agent does not remove a check on its own" --drop false
unstamped "and it runs again" "failed: 'false'"
user2 false drop 'fine, drop it' >/dev/null
val --drop false >/dev/null
check "with the user's words the check goes and the rest stamps" "0 true" "$? $(fresh "$REPO2")"
check_contains "the user's words are in the log" "the user said: fine, drop it" "$(cat "$REPO2/.factory/log.md")"

# 5h. A replacement needs proof and the independent reviewer; until then the old check stays
val --check 'test -f flag' >/dev/null
for miss in "--with true" "--proof seen"; do
  # shellcheck disable=SC2086 # two words
  check_contains "a replacement with only '$miss' is refused" "a replacement needs proof" "$(rethink2 'test -f flag' replace $miss)"
done
check_contains "a replacement whose exit code can hide a failure is refused" "joins commands" "$(rethink2 'test -f flag' replace --with 'false; true' --proof seen)"
rethink2 'test -f flag' replace --with 'test ! -f flag' --proof 'failed with the flag, passes without' >/dev/null
unstamped "an unconfirmed replacement" "waits for an answer: 'test -f flag'"
unstamped "the old check dropped before the reviewer confirmed" "an agent does not remove a check on its own" --drop 'test -f flag'
confirm2() { bash "$GATE" record-review --root "$REPO2" --provider codex --verdict clean --confirms "$1" "${@:2}" 2>&1; }
check_contains "an inline pass does not confirm" "independent reviewer" "$(confirm2 'test -f flag' --inline)"
bash "$GATE" brief --root "$REPO2" --target impl >/dev/null
check_contains "the brief hands the proposal to the reviewer" "failed with the flag, passes without" "$(cat "$REPO2/.factory/inspect-prompt.md")"
HEAD2=$(git -C "$REPO2" rev-parse HEAD)
check_contains "confirming something nobody proposed is refused" "no replacement" "$(confirm2 'nope' --head "$HEAD2")"
confirm2 'test -f flag' --head "$HEAD2" >/dev/null
val --drop 'test -f flag' >/dev/null
check "a confirmed replacement takes the old check's place" "0 true true" "$? $(fresh "$REPO2") $(jq -c '.["feat/std"].checks | index(["test ! -f flag"]) != null' "$REPO2/.factory/checks.json")"

printf 'test -f "%s"\n' "$T/now" > "$T/flaky.sh"
val --check "bash '$T/flaky.sh'" >/dev/null; touch "$T/now"; val >/dev/null; rm "$T/now"
unstamped "a pass in between starts the count again" "failed: 'bash"
touch "$T/now"; val >/dev/null
check "one failure after a pass does not ask" "0 true" "$? $(fresh "$REPO2")"

# 5d. The commands that took the agent's word are gone and name the new one
for c in stamp-begin stamp-clean; do
  bash "$GATE" stamp-fail --root "$REPO2"
  out=$(bash "$GATE" "$c" --root "$REPO2" 2>&1); rc=$?
  check "$c writes nothing" "1 false" "$rc $(fresh "$REPO2")"
  check_contains "$c names validate" "validate --root" "$out"
done
rm -f "$REPO2/.factory/checks.json"

# Clean validation run
stamp "$REPO2"
check "a clean stamp is fresh" "true" "$(fresh "$REPO2")"

# 6. Any edit invalidates the stamp at once, with no PostToolUse hook
echo "formatted" >> "$REPO2/a.txt"
check "shell edit invalidates stamp immediately" "false" "$(fresh "$REPO2")"
git -C "$REPO2" add a.txt && git -C "$REPO2" commit -q -m "format"
check "new commit invalidates previous tree-hash stamp" "false" "$(fresh "$REPO2")"

# 7. Branch switch invalidates stamp!
stamp "$REPO2"
git -C "$REPO2" checkout -q -b feat/other
check "branch switch invalidates stamp" "false" "$(fresh "$REPO2")"
git -C "$REPO2" checkout -q feat/std

# 9. A stamp belongs to its own worktree, also with spaces in the path
bash "$GATE" init --root "$WT" --task "Worktree task" --stakes standard --tier 2 >/dev/null
check "another worktree's stamp does not count" "true false" "$(fresh "$REPO2") $(fresh "$WT")"
stamp "$WT"
check "a worktree with a space in its path has its own stamp" "true" "$(fresh "$WT")"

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

# 12. A bump without --step keeps current_step intact (19j covers the push budget)
bash "$GATE" advance --root "$REPO2" --step pack >/dev/null
for _ in 1 2 3 4 5 6; do
  bash "$GATE" advance --root "$REPO2" --bump push_count >/dev/null
done
check "bump push_count without --step does not complete pack" "no" \
  "$(jq -r '.completed_steps | index("pack") != null | if . then "yes" else "no" end' "$REPO2/.factory/state.json")"

# 12b. Validate flake re-runs are counted in state without moving the cursor
bash "$GATE" advance --root "$REPO2" --bump flake_reruns >/dev/null
bash "$GATE" advance --root "$REPO2" --bump flake_reruns >/dev/null
check "bump flake_reruns counts environment-flake re-runs" "2" \
  "$(jq -r '.flake_reruns // 0' "$REPO2/.factory/state.json")"
check "bump flake_reruns keeps current_step" "pack" \
  "$(jq -r '.current_step' "$REPO2/.factory/state.json")"
before2=$(cat "$REPO2/.factory/state.json")
out=$(bash "$GATE" advance --root "$REPO2" --step ship --bump flake_reruns 2>&1); rc=$?
check "a third flake re-run refuses" "1" "$rc"
check_contains "flake refusal says why" "Factory: the flake re-run budget is used up (2 of 2 re-runs)" "$out"
check_contains "flake refusal names the fix" "Next: stop and escalate to the user with the failing check and the evidence that it is a flake (Andon Cord)." "$out"
check "a refused bump changes nothing, its --step included" "$before2" "$(cat "$REPO2/.factory/state.json")"

# 13. Archive uniqueness (two archives same day/branch never clobber) & clean
arch_path1=$(bash "$GATE" archive --root "$REPO2")
check "archive #1 succeeds" "0" "$?"
check "archive #1 file exists in git-common-dir" "yes" "$([ -f "$arch_path1" ] && echo yes || echo no)"
arch_path2=$(bash "$GATE" archive --root "$REPO2")
check "archive #2 succeeds" "0" "$?"
check "archive #2 does not clobber archive #1" "yes" "$([ "$arch_path1" != "$arch_path2" ] && [ -f "$arch_path2" ] && echo yes || echo no)"
bash "$GATE" clean --root "$REPO2" >/dev/null
check "clean removes .factory/" "no" "$([ -d "$REPO2/.factory" ] && echo yes || echo no)"

# 14. Regression tests for Phase 4 QA findings:
# 14a. next after init -> advance -> terminal
REPO3="$T/qa regression"
git init -q -b main "$REPO3"
git -C "$REPO3" config user.email "test@example.com"
git -C "$REPO3" config user.name "Test"
echo "1" > "$REPO3/x.txt"
git -C "$REPO3" add x.txt && git -C "$REPO3" commit -q -m "init"
git -C "$REPO3" checkout -q -b feat/qa

bash "$GATE" init --root "$REPO3" --task "Test routing" --stakes standard --tier 2 >/dev/null
nxt1=$(bash "$GATE" next --root "$REPO3")
check "next succeeds after init (exit 0)" "0" "$?"
check "next after order on tier 2 is test-first" "test-first" "$(echo "$nxt1" | jq -r '.next_step')"
bash "$GATE" advance --root "$REPO3" --step ship >/dev/null
nxt_end=$(bash "$GATE" next --root "$REPO3")
check "next at terminal step ship is done" "done" "$(echo "$nxt_end" | jq -r '.next_step')"

# 14b. set-stakes high rebuilds route to include blueprint & redline
bash "$GATE" clean --root "$REPO3"
bash "$GATE" init --root "$REPO3" --task "Promote stakes" --stakes standard --tier 2 >/dev/null
bash "$GATE" set-stakes --root "$REPO3" --stakes high >/dev/null
check "set-stakes high rebuilds route with spike" "spike" "$(bash "$GATE" next --root "$REPO3" | jq -r '.next_step')"

# 14c. plan-only mode on tier 2 terminates before test-first
bash "$GATE" clean --root "$REPO3" >/dev/null
bash "$GATE" init --root "$REPO3" --task "Plan only" --stakes standard --tier 2 --mode plan-only >/dev/null
check "plan-only on tier 2 stops at order (next=done)" "done" "$(bash "$GATE" next --root "$REPO3" | jq -r '.next_step')"

# 14d. auto_ship: false and auto_ship_max_stakes: low actually gate merge!
bash "$GATE" clean --root "$REPO3" >/dev/null
mkdir -p "$REPO3/.agents"
printf '{"auto_ship":false}\n' > "$REPO3/.agents/factory.json"
git -C "$REPO3" add .agents/factory.json && git -C "$REPO3" commit -q -m "disable auto_ship"
bash "$GATE" clean --root "$REPO3"
bash "$GATE" init --root "$REPO3" --task "Std auto_ship check" --stakes standard --tier 2 >/dev/null
stamp "$REPO3"
check "auto_ship:false in the repository forces the ask on a standard merge" "ask force_ask 2" \
  "$(hooks "$REPO3" "\"$GATE\" merge --root \"$REPO3\"")"
printf '{"auto_ship":true,"auto_ship_max_stakes":"low"}\n' > "$REPO3/.agents/factory.json"
git -C "$REPO3" add .agents/factory.json && git -C "$REPO3" commit -q -m "cap auto_ship to low"
stamp "$REPO3"
check "auto_ship_max_stakes:low in the repository forces the ask on a standard merge" "ask force_ask 2" \
  "$(hooks "$REPO3" "\"$GATE\" merge --root \"$REPO3\"")"
git -C "$REPO3" rm -q .agents/factory.json && git -C "$REPO3" commit -q -m "cleanup config"

# 14e. A failed rerun retires the prior clean stamp
stamp "$REPO3"
bash "$GATE" validate --root "$REPO3" --check false >/dev/null 2>&1
check "a failed validate retires the prior clean stamp" "false" \
  "$(FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$REPO3" --json | jq -r '.stamp_fresh')"
bash "$GATE" stamp-fail --root "$REPO3" >/dev/null
check "stamp-fail leaves stamp_fresh false" "false" \
  "$(FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$REPO3" --json | jq -r '.stamp_fresh')"

# 14f. standalone record-review without active work order exits 0 cleanly
bash "$GATE" clean --root "$REPO3" >/dev/null
bash "$GATE" record-review --root "$REPO3" --target blueprint --provider codex --verdict clean --blockers 0
check "standalone record-review exits 0 with no work order" "0" "$?"

# 14g. detached HEAD validation succeeds cleanly
DET_SHA=$(git -C "$REPO3" rev-parse HEAD)
git -C "$REPO3" checkout -q "$DET_SHA"
stamp "$REPO3"
check "detached HEAD validation stamp_fresh is true" "true" \
  "$(FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$REPO3" --json | jq -r '.stamp_fresh')"
git -C "$REPO3" checkout -q feat/qa

# 14h. real Orca worker preamble ("Your task ID is ...") suppresses SessionStart on AGY & Claude
bash "$GATE" clean --root "$REPO3"
bash "$GATE" init --root "$REPO3" --task "Worker test" --stakes standard --tier 2 >/dev/null
agy_real_worker=$(jq -n --arg cwd "$REPO3" '{cwd:$cwd,hookEventName:"SessionStart",lastUserInput:"Your task ID is task_abc. Do read-only review."}' | bash "$AGY_HOOK")
check "AGY SessionStart suppressed for real Orca preamble" "{}" "$agy_real_worker"
claude_real_worker=$(jq -n --arg cwd "$REPO3" '{cwd:$cwd,hook_event_name:"SessionStart",prompt:"Your task ID is task_abc. FACTORY_SUPPRESS_SESSION_START: 1"}' | bash "$CLAUDE_HOOK")
check "Claude SessionStart suppressed for real Orca preamble" "" "$claude_real_worker"
# A prompt larger than a pipe holds, with the preamble at its start: about 100 KB, under Linux's limit for one argument
long_prompt() { jq -n --arg cwd "$REPO3" --arg first "$1" '($first + "\n" + ("one more line of a long task text\n" * 3000)) as $p | {cwd:$cwd,hook_event_name:"SessionStart",hookEventName:"SessionStart",prompt:$p,lastUserInput:$p}'; }
check "Claude SessionStart suppressed for a long worker prompt" "" "$(long_prompt "Your task ID is task_abc." | bash "$CLAUDE_HOOK")"
check "Codex SessionStart suppressed for a long worker prompt" "" "$(long_prompt "Your task ID is task_abc." | bash "$CODEX_HOOK")"
check "AGY SessionStart suppressed for a long worker prompt" "{}" "$(long_prompt "Your task ID is task_abc." | bash "$AGY_HOOK")"
check_contains "a long prompt without a preamble still shows the order" "Work Order" "$(long_prompt "Please continue." | bash "$CLAUDE_HOOK")"

# 14i. repin-inspect rewrites only the Pinned HEAD line to the current HEAD
OLD_SHA=$(git -C "$REPO3" rev-parse HEAD)
BASE_SHA=$(git -C "$REPO3" rev-parse main)
printf 'Read-only review worker\nPinned HEAD: %s\nBase: %s\nNote: Pinned HEAD: %s stays\n' \
  "$OLD_SHA" "$BASE_SHA" "$OLD_SHA" > "$REPO3/.factory/inspect-prompt.md"
echo "fix" >> "$REPO3/x.txt"
git -C "$REPO3" commit -qam "fix after review"
NEW_SHA=$(git -C "$REPO3" rev-parse HEAD)
bash "$GATE" repin-inspect --root "$REPO3" >/dev/null
check "repin-inspect exits 0" "0" "$?"
check "repin-inspect pins current HEAD" "Pinned HEAD: $NEW_SHA" "$(sed -n 2p "$REPO3/.factory/inspect-prompt.md")"
check "repin-inspect leaves Base line untouched" "Base: $BASE_SHA" "$(sed -n 3p "$REPO3/.factory/inspect-prompt.md")"
check "repin-inspect only rewrites the line-leading pin" "Note: Pinned HEAD: $OLD_SHA stays" "$(sed -n 4p "$REPO3/.factory/inspect-prompt.md")"
echo "dirty" >> "$REPO3/x.txt"
bash "$GATE" repin-inspect --root "$REPO3" >/dev/null 2>&1
check "repin-inspect refuses a dirty tree" "1" "$?"
git -C "$REPO3" checkout -q -- x.txt
printf 'Base: %s\n' "$BASE_SHA" > "$REPO3/.factory/inspect-prompt.md"
bash "$GATE" repin-inspect --root "$REPO3" >/dev/null 2>&1
check "repin-inspect fails without a Pinned HEAD line" "1" "$?"

# 15. Budget rule: stop only when a cycle beyond the budget would be needed (#9)
REPO4="$T/budget rules"
git init -q -b main "$REPO4"
git -C "$REPO4" config user.email "test@example.com"
git -C "$REPO4" config user.name "Test"
echo "1" > "$REPO4/x.txt"
git -C "$REPO4" add x.txt && git -C "$REPO4" commit -q -m "init"
git -C "$REPO4" checkout -q -b feat/budget
bash "$GATE" init --root "$REPO4" --task "Budget" --stakes standard --tier 2 --mode no-auto-ship >/dev/null
check "init creates empty log.md (#19)" "yes" "$([ -f "$REPO4/.factory/log.md" ] && [ ! -s "$REPO4/.factory/log.md" ] && echo yes || echo no)"
echo "kept" > "$REPO4/.factory/log.md"
state4=$(cat "$REPO4/.factory/state.json")
out=$(bash "$GATE" init --root "$REPO4" --task "Other" --stakes standard --tier 2 2>&1); rc=$?
check "init over an existing order refuses" "1" "$rc"
check_contains "init refusal names the order it would replace" "already has a work order, at step order on feat/budget" "$out"
check_contains "init refusal names the fix" "Next: finish it, or run \"$GATE\" archive --root" "$out"
check_contains "init refusal names clean" "&& \"$GATE\" clean --root" "$out"
check "a refused init leaves the state alone" "$state4" "$(cat "$REPO4/.factory/state.json")"
check "a refused init leaves the log alone" "kept" "$(cat "$REPO4/.factory/log.md")"
echo '{broken' > "$REPO4/.factory/state.json"
out=$(bash "$GATE" init --root "$REPO4" --task "Other" --stakes standard --tier 2 2>&1); rc=$?
check "init over an unreadable order refuses" "1" "$rc"
check_contains "unreadable-order refusal names the fix" "Next: ask the user to repair or remove" "$out"
printf '%s\n' "$state4" > "$REPO4/.factory/state.json"
bash "$GATE" set-stakes --root "$REPO4" --stakes high >/dev/null
bash "$GATE" archive --root "$REPO4" >/dev/null && bash "$GATE" clean --root "$REPO4"
bash "$GATE" init --root "$REPO4" --task "Budget" --stakes standard --tier 2 --mode no-auto-ship >/dev/null
check "a new order does not inherit the last one's stakes floor" "standard" "$(jq -r '.stakes_floor' "$REPO4/.factory/state.json")"
for _ in 1 2; do bash "$GATE" record-review --root "$REPO4" --target impl --inline --provider codex --verdict blocked --findings "$(findings)" >/dev/null 2>&1; done
bash "$GATE" record-review --root "$REPO4" --target impl --inline --provider codex --verdict clean --blockers 0 >/dev/null
check "second cycle ended clean keeps budgets_ok true" "true" "$(bash "$GATE" next --root "$REPO4" | jq -r '.budgets_ok')"
for _ in 1 2; do bash "$GATE" record-review --root "$REPO4" --target impl --inline --provider codex --verdict blocked --findings "$(findings)" >/dev/null 2>&1; done
check "a third review cycle trips budgets_ok" "false" "$(bash "$GATE" next --root "$REPO4" | jq -r '.budgets_ok')"
bash "$GATE" clean --root "$REPO4"
bash "$GATE" init --root "$REPO4" --task "Budget" --stakes standard --tier 2 --mode no-auto-ship >/dev/null
bash "$GATE" advance --root "$REPO4" --bump ci_cycles >/dev/null
bash "$GATE" advance --root "$REPO4" --bump ci_cycles >/dev/null
check "second CI cycle keeps budgets_ok true" "true" "$(bash "$GATE" next --root "$REPO4" | jq -r '.budgets_ok')"
out=$(bash "$GATE" advance --root "$REPO4" --bump ci_cycles 2>&1); rc=$?
check "a third CI cycle refuses" "1" "$rc"
check_contains "CI refusal says why" "Factory: the CI fix budget is used up (2 of 2 cycles)" "$out"
check_contains "CI refusal names the fix" "Next: stop and escalate to the user with the failing CI check (Andon Cord)." "$out"
check "a refused CI cycle is not counted" "2" "$(jq -r '.ci_cycles' "$REPO4/.factory/state.json")"
bash "$GATE" clean --root "$REPO4"
bash "$GATE" init --root "$REPO4" --task "Budget" --stakes standard --tier 2 --mode no-auto-ship >/dev/null
for _ in 1 2 3 4 5 6; do bash "$GATE" advance --root "$REPO4" --bump push_count >/dev/null; done
check "sixth recorded push keeps budgets_ok true" "true" "$(bash "$GATE" next --root "$REPO4" | jq -r '.budgets_ok')"

# 16. no-auto-ship mode reports auto_ship_allowed false (#14)
check "no-auto-ship status reports auto_ship_allowed false" "false" \
  "$(FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$REPO4" --json | jq -r '.auto_ship_allowed')"
bash "$GATE" clean --root "$REPO4"
bash "$GATE" init --root "$REPO4" --task "Budget" --stakes standard --tier 2 >/dev/null
check "full mode status reports auto_ship_allowed true" "true" \
  "$(FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$REPO4" --json | jq -r '.auto_ship_allowed')"

# 17. One-line confirmations and terminal state (#19)
check_contains "validate prints confirmation" "validate: all 1 checks passed" "$(bash "$GATE" validate --root "$REPO4" --check true 2>/dev/null)"
check_contains "record-review prints confirmation" "record-review:" \
  "$(bash "$GATE" record-review --root "$REPO4" --target impl --inline --provider codex --verdict clean --blockers 0)"
bash "$GATE" advance --root "$REPO4" --step pack >/dev/null
bash "$GATE" advance --root "$REPO4" --step done >/dev/null
check "advance --step done completes the last step" "yes" \
  "$(jq -r '.completed_steps | index("pack") != null | if . then "yes" else "no" end' "$REPO4/.factory/state.json")"
check "finished work order shows current_step done in status" "done" \
  "$(FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$REPO4" --json | jq -r '.state.current_step')"
check "finished work order next_step is done" "done" "$(bash "$GATE" next --root "$REPO4" | jq -r '.next_step')"

# 18. brief writes the pinned review brief; record-review ties a review to the pinned commit
REPO5="$T/brief repo"
git init -q -b main "$REPO5"
git -C "$REPO5" config user.email "test@example.com"
git -C "$REPO5" config user.name "Test"
echo "1" > "$REPO5/x.txt"
git -C "$REPO5" add x.txt && git -C "$REPO5" commit -q -m "init"
git -C "$REPO5" checkout -q -b feat/brief
echo "2" >> "$REPO5/x.txt" && git -C "$REPO5" commit -qam "change"
SCRATCH="$T/scratch"
mkdir -p "$SCRATCH"

# 18a. Outside a work order, brief needs --out, and --out must be outside the repository
out=$(bash "$GATE" brief --root "$REPO5" --target impl 2>&1); rc=$?
check "brief without work order or --out refuses" "1" "$rc"
check_contains "brief without --out names the fix" "Next: re-run with --out" "$out"
out=$(bash "$GATE" brief --root "$REPO5" --target impl --out "$REPO5/brief.md" 2>&1); rc=$?
check "brief --out inside the repository refuses" "1" "$rc"
check_contains "brief --out inside repo names the fix" "Next: pass an --out path outside" "$out"
check "refused --out leaves the tree clean" "" "$(git -C "$REPO5" status --porcelain)"
out=$(bash "$GATE" brief --root "$REPO5" --target impl --out "$SCRATCH/missing/impl.md" 2>&1); rc=$?
check "brief --out into a missing directory refuses" "1" "$rc"
check_contains "missing --out directory names the fix" "Next: create that directory" "$out"
bash "$GATE" brief --root "$REPO5" --target impl --out "$SCRATCH/impl.md" >/dev/null
check "standalone brief --out exits 0" "0" "$?"
check "standalone brief pins HEAD" "yes" \
  "$(grep -qx "Pinned HEAD: $(git -C "$REPO5" rev-parse HEAD)" "$SCRATCH/impl.md" && echo yes || echo no)"

# 18b. Bad target and dirty tree refuse with a Next: line
bash "$GATE" init --root "$REPO5" --task "Brief" --stakes standard --tier 2 >/dev/null
out=$(bash "$GATE" brief --root "$REPO5" --target code 2>&1); rc=$?
check "brief with an unknown target refuses" "1" "$rc"
check_contains "unknown target names the fix" "Next: re-run with --target impl or --target blueprint" "$out"
echo "wip" >> "$REPO5/x.txt"
out=$(bash "$GATE" brief --root "$REPO5" --target impl 2>&1); rc=$?
check "brief on a dirty tree refuses" "1" "$rc"
check_contains "dirty-tree brief names the fix" "Next: commit or discard the changes, then run" "$out"
git -C "$REPO5" checkout -q -- x.txt

# 18c. brief --target impl writes .factory/inspect-prompt.md with pin, base, rules and suppression
PIN1=$(git -C "$REPO5" rev-parse HEAD)
bash "$GATE" brief --root "$REPO5" --target impl >/dev/null
check "brief --target impl exits 0" "0" "$?"
BRIEF="$REPO5/.factory/inspect-prompt.md"
check "brief pins HEAD" "Pinned HEAD: $PIN1" "$(grep '^Pinned HEAD: ' "$BRIEF")"
check "brief writes the base line" "Base: main" "$(grep '^Base: ' "$BRIEF")"
check_contains "brief writes the merge base" "Merge base: $(git -C "$REPO5" merge-base main HEAD)" "$(cat "$BRIEF")"
check_contains "brief writes the suppression line" "FACTORY_SUPPRESS_SESSION_START: 1" "$(cat "$BRIEF")"
check_contains "brief forbids edits" "Do not edit files" "$(cat "$BRIEF")"
check_contains "impl brief allows read-only validation" "read-only validation" "$(cat "$BRIEF")"
check_contains "brief writes the context marker" "## Task context" "$(cat "$BRIEF")"
check "brief leaves the tree clean" "" "$(git -C "$REPO5" status --porcelain)"

# 18d. Re-running brief re-pins and keeps the appended context exactly once
printf 'Check the retry loop first.\n' >> "$BRIEF"
echo "3" >> "$REPO5/x.txt" && git -C "$REPO5" commit -qam "fix"
PIN2=$(git -C "$REPO5" rev-parse HEAD)
bash "$GATE" brief --root "$REPO5" --target impl >/dev/null
check "re-run brief pins the new HEAD" "Pinned HEAD: $PIN2" "$(grep '^Pinned HEAD: ' "$BRIEF")"
check "re-run brief keeps the context once" "1" "$(grep -c 'Check the retry loop first.' "$BRIEF")"
check "re-run brief keeps one marker" "1" "$(grep -c '^## Task context' "$BRIEF")"

# 18e. repin-inspect on a gate-written brief behaves like brief --target impl
printf 'Context line two.\n' >> "$BRIEF"
echo "4" >> "$REPO5/x.txt" && git -C "$REPO5" commit -qam "fix two"
PIN3=$(git -C "$REPO5" rev-parse HEAD)
bash "$GATE" repin-inspect --root "$REPO5" >/dev/null
check "repin-inspect alias re-pins a gate brief" "Pinned HEAD: $PIN3" "$(grep '^Pinned HEAD: ' "$BRIEF")"
check "repin-inspect alias keeps context" "1" "$(grep -c 'Context line two.' "$BRIEF")"

# 18f. brief --target blueprint writes .factory/redline-prompt.md and names the spec
echo "# Spec" > "$REPO5/.factory/spec.md"
bash "$GATE" brief --root "$REPO5" --target blueprint >/dev/null
check "brief --target blueprint exits 0" "0" "$?"
check_contains "blueprint brief names the spec" "Blueprint: .factory/spec.md" "$(cat "$REPO5/.factory/redline-prompt.md")"

# 18g. record-review records the pinned commit, not the current HEAD
echo "5" >> "$REPO5/x.txt" && git -C "$REPO5" commit -qam "after review"
bash "$GATE" record-review --root "$REPO5" --target impl --provider codex --verdict clean --blockers 0 --head "$PIN3" >/dev/null
check "record-review records the pinned HEAD" "$PIN3" "$(jq -r '.reviews[-1].head' "$REPO5/.factory/state.json")"
check "pinned review is not inline" "false" "$(jq -r '.reviews[-1].inline' "$REPO5/.factory/state.json")"
bash "$GATE" record-review --root "$REPO5" --target impl --inline --provider claude --verdict clean --blockers 0 >/dev/null
check "--inline records the current HEAD" "$(git -C "$REPO5" rev-parse HEAD)" "$(jq -r '.reviews[-1].head' "$REPO5/.factory/state.json")"
check "--inline is recorded" "true" "$(jq -r '.reviews[-1].inline' "$REPO5/.factory/state.json")"

# 18g2. A verdict counts only for the commit the reviewer was given, even when brief ran again since
bash "$GATE" brief --root "$REPO5" --target impl >/dev/null
PIN4=$(git -C "$REPO5" rev-parse HEAD)
before5=$(jq '.reviews | length' "$REPO5/.factory/state.json")
out=$(bash "$GATE" record-review --root "$REPO5" --target impl --provider codex --verdict clean --blockers 0 --head "$PIN3" 2>&1); rc=$?
check "a verdict on the commit before a re-pin refuses" "1" "$rc"
check_contains "re-pin refusal names both commits" "the reviewer covered ${PIN3:0:12}, but the brief now pins ${PIN4:0:12}" "$out"
check_contains "re-pin refusal names the fix" "Next: have the reviewer review $PIN4 from" "$out"
check "a refused verdict credits no commit" "$before5" "$(jq '.reviews | length' "$REPO5/.factory/state.json")"
for bad5 in "" HEAD "${PIN4:0:4}"; do
  out=$(bash "$GATE" record-review --root "$REPO5" --target impl --provider codex --verdict clean --blockers 0 ${bad5:+--head "$bad5"} 2>&1); rc=$?
  check "record-review with head '$bad5' refuses" "1" "$rc"
  check_contains "head '$bad5' refusal names the fix" "Next: add --head <the commit SHA the reviewer named in its verdict>" "$out"
done
check "refused heads credit no commit" "$before5" "$(jq '.reviews | length' "$REPO5/.factory/state.json")"
bash "$GATE" record-review --root "$REPO5" --target impl --provider codex --verdict clean --blockers 0 --head "${PIN4:0:12}" >/dev/null 2>&1
check "a short SHA of the pinned commit is accepted" "$PIN4" "$(jq -r '.reviews[-1].head' "$REPO5/.factory/state.json")"
bash "$GATE" record-review --root "$REPO5" --target impl --provider codex --verdict clean --blockers 0 --head "$(printf '%s' "$PIN4" | tr 'a-f' 'A-F')" >/dev/null 2>&1
check "an uppercase SHA is accepted" "0" "$?"
bash "$GATE" brief --root "$REPO5" --target blueprint >/dev/null
bash "$GATE" record-review --root "$REPO5" --target blueprint --provider codex --verdict clean --blockers 0 --head "$PIN3" >/dev/null 2>&1
check "a blueprint verdict on another commit refuses too" "1" "$?"
bash "$GATE" record-review --root "$REPO5" --target blueprint --provider codex --verdict clean --blockers 0 --head "$PIN4" >/dev/null 2>&1
check "a blueprint verdict is recorded at its own commit" "blueprint $PIN4" "$(jq -r '.reviews[-1] | "\(.target) \(.head)"' "$REPO5/.factory/state.json")"
check_contains "brief asks the reviewer to name the commit" "with the full SHA you reviewed" "$(cat "$BRIEF")"

# 18h. record-review without a brief refuses and names both fixes
rm -f "$REPO5/.factory/inspect-prompt.md"
out=$(bash "$GATE" record-review --root "$REPO5" --target impl --provider codex --verdict clean --blockers 0 2>&1); rc=$?
check "record-review without a brief refuses" "1" "$rc"
check_contains "no-brief refusal names brief" "Next: run" "$out"
check_contains "no-brief refusal names brief command" "brief --root" "$out"
check_contains "no-brief refusal names --inline" "--inline" "$out"

# 18i. Review cycles are derived per target from recorded reviews
bash "$GATE" clean --root "$REPO5"
bash "$GATE" init --root "$REPO5" --task "Cycles" --stakes standard --tier 4 >/dev/null
rr() { bash "$GATE" record-review --root "$REPO5" --inline --provider codex --findings "$(findings)" "$@"; }
rr --target blueprint --verdict blocked >/dev/null
rr --target blueprint --verdict clean >/dev/null
rr --target impl --verdict blocked >/dev/null 2>&1
rr --target impl --verdict clean >/dev/null
check "one cycle per target counts as 1, not 2" "1" "$(jq -r '.review_cycles' "$REPO5/.factory/state.json")"
rr --target impl --verdict blocked >/dev/null 2>&1
rr --target impl --verdict blocked >/dev/null 2>&1
check "blocked passes followed by a later pass count" "2" "$(jq -r '.review_cycles' "$REPO5/.factory/state.json")"
check "budgets_ok while the last pass is pending" "true" "$(bash "$GATE" next --root "$REPO5" | jq -r '.budgets_ok')"
bash "$GATE" clean --root "$REPO5"
bash "$GATE" init --root "$REPO5" --task "Andon" --stakes standard --tier 2 >/dev/null
rr --target impl --verdict blocked >/dev/null 2>&1
rr --target impl --verdict blocked >/dev/null 2>&1
out=$(rr --target impl --verdict blocked 2>&1); rc=$?
check "third blocked pass is still recorded" "0" "$rc"
check_contains "third blocked pass prints the Andon line" "Factory: impl review still blocked after 2 fix cycles" "$out"
check_contains "Andon line names the next step" "Next: stop and escalate to the user" "$out"
check "third blocked pass is stored" "3" "$(jq -r '.reviews | length' "$REPO5/.factory/state.json")"

# 18j. advance --bump review_cycles is ignored with a note; --step still applies
out=$(bash "$GATE" advance --root "$REPO5" --step build --bump review_cycles 2>&1 >/dev/null); rc=$?
check "advance --bump review_cycles still exits 0" "0" "$rc"
check_contains "ignored bump explains itself" "--bump review_cycles was ignored" "$out"
check_contains "ignored bump names the next step" "Next: nothing to do" "$out"
check "ignored bump leaves the derived count" "2" "$(jq -r '.review_cycles' "$REPO5/.factory/state.json")"
check "advance still moves the cursor" "build" "$(jq -r '.current_step' "$REPO5/.factory/state.json")"

# 18k. A block names a real failure in full, or it is a note
bash "$GATE" clean --root "$REPO5"; bash "$GATE" init --root "$REPO5" --task "Blocks" --stakes standard --tier 2 >/dev/null
count5() { jq '.reviews | length' "$REPO5/.factory/state.json"; }
block5() { bash "$GATE" record-review --root "$REPO5" --inline --provider codex --verdict blocked "$@" 2>&1; }
out=$(block5 --blockers 1); rc=$?
check "a block without findings is refused" "1 0" "$rc $(count5)"
for key in point where failure trigger cause uncovered; do
  jq --arg k "$key" '.[0][$k] = " "' "$(findings)" > "$T/gap.json"
  out=$(block5 --findings "$T/gap.json"); rc=$?
  check "a block without '$key' is refused" "1 0" "$rc $(count5)"
  check_contains "the refusal names '$key' and what to do" "blocker 1 has no $key" "$out"
done
for bad in '[]' '{}' '["x"]' 'not json'; do
  echo "$bad" > "$T/gap.json"
  block5 --findings "$T/gap.json" >/dev/null
  check "findings '$bad' do not support a block" "1 0" "$? $(count5)"
done
check_contains "the refusal says what becomes of a note" "is a note, so take it out" "$out"
# A security hole that is hard to trigger still blocks: the field asks for a trigger, not for a likely one.
jq '.[0].trigger = "two logins within the same millisecond"' "$(findings "session fixation")" > "$T/rare.json"
block5 --findings "$T/rare.json" >/dev/null
check "a hard to trigger hole still blocks" "0 blocked 1" "$? $(jq -r '.reviews[-1] | "\(.verdict) \(.blockers)"' "$REPO5/.factory/state.json")"

# 18l. The old mistake: round after round on one point. After the second block, no review until its need is answered
brief5() { bash "$GATE" brief --root "$REPO5" --target impl 2>&1; }
block5 --findings "$(findings "id compare")" >/dev/null
check_contains "after one block on a point the next brief is written" "brief: wrote" "$(brief5)"
check_contains "the brief hands the point's name to the next reviewer" "  - id compare" "$(cat "$REPO5/.factory/inspect-prompt.md")"
block5 --findings "$(findings "id compare")" >/dev/null
out=$(brief5); rc=$?
check "after the second block on it, no third review" "1" "$rc"
check_contains "the refusal asks first what we need to know" "rethink --root \"$(git -C "$REPO5" rev-parse --show-toplevel)\" --about 'id compare' --need" "$out"
bash "$GATE" record-review --root "$REPO5" --inline --provider codex --verdict clean >/dev/null 2>&1
check "nor can an inline pass skip the question" "1 3" "$? $(count5)"
bash "$GATE" brief --root "$REPO5" --target blueprint >/dev/null 2>&1
check "a blueprint review is not held up by it" "0" "$?"
rethink5() { bash "$GATE" rethink --root "$REPO5" --about "id compare" --need "same job" --assumes "ids can differ" --direct "the hash" --next "$@" 2>&1; }
rethink5 ask --recommend "leave it as it is" >/dev/null
check_contains "asking holds only that point: the next review goes on" "brief: wrote" "$(brief5)"
check_contains "the reviewer sees what waits" "  - id compare (ask, waits for an answer. We need to know: same job" "$(cat "$REPO5/.factory/inspect-prompt.md")"
before=$(count5); out=$(block5 --findings "$(findings "id compare")"); rc=$?
check "a point that waits for the user is not blocked again" "1 $before" "$rc $(count5)"
check_contains "the refusal says what to do with the finding" "take it out" "$out"
block5 --findings "$(findings "another failure")" >/dev/null
check "another point still blocks" "0 $((before + 1))" "$? $(count5)"
bash "$GATE" record-review --root "$REPO5" --inline --provider codex --verdict clean >/dev/null
bash "$GATE" validate --root "$REPO5" --check true >/dev/null
out=$(bash "$GATE" push --root "$REPO5" 2>&1); rc=$?
check "nothing is published while it waits" "1" "$rc"
check_contains "and the refusal names it" "'id compare' waits for an answer" "$out"
bash "$GATE" rethink --root "$REPO5" --about "id compare" --next fix --user "repair it" >/dev/null
out=$(bash "$GATE" push --root "$REPO5" 2>&1); rc=$?
check_contains "the clean review from before the user's fix does not publish it" "no review since it was decided to fix 'id compare'" "$rc $out"
bash "$GATE" record-review --root "$REPO5" --inline --provider codex --verdict clean >/dev/null
check_not_contains "a review after it does" "no review since" "$(bash "$GATE" push --root "$REPO5" 2>&1)"
rethink5 replace --with "the hash" --proof "fails on another job" >/dev/null
block5 --findings "$(findings "id compare")" >/dev/null
check "the reviewer may still block a replacement that waits" "0" "$?"
bash "$GATE" record-review --root "$REPO5" --inline --provider codex --verdict clean >/dev/null
bash "$GATE" rethink --root "$REPO5" --about "id compare" --next drop --user "leave it" >/dev/null
check_not_contains "with the user's words it no longer holds the push" "waits for an answer" "$(bash "$GATE" push --root "$REPO5" 2>&1)"
brief5 >/dev/null
check_contains "the reviewer sees the user's words" "  - id compare (drop, the user said: leave it" "$(cat "$REPO5/.factory/inspect-prompt.md")"
block5 --findings "$(findings "id compare")" >/dev/null; brief5 >/dev/null
check "a further block on it asks again" "1" "$?"

# 18n. The brief names test files that lose lines, also when the agent went around the gate
mkdir -p "$REPO5/test"; printf 'one\ntwo\n' > "$REPO5/test/total.test.js"; echo x > "$REPO5/test/added.test.js"
git -C "$REPO5" add test && git -C "$REPO5" commit -q -m "tests on the base"
git -C "$REPO5" branch -f main HEAD
rethink5 fix >/dev/null; brief5 >/dev/null
check_not_contains "no test lost lines yet" "lose lines" "$(cat "$REPO5/.factory/inspect-prompt.md")"
echo one > "$REPO5/test/total.test.js"; echo y >> "$REPO5/test/added.test.js"; echo z > "$REPO5/latest.txt"
git -C "$REPO5" add . && git -C "$REPO5" commit -q -m "drop an assertion"
brief5 >/dev/null
check "only the test file that lost a line is named" "test/total.test.js" "$(sed -n '/lose lines/,/^- /p' "$REPO5/.factory/inspect-prompt.md" | sed -n 's/^  - //p')"
check_contains "the reviewer blocks a removal on the builder's word" "removed, skipped or weakened on the builder's word" "$(cat "$REPO5/.factory/inspect-prompt.md")"

# 18m. The brief carries the rule for blocking
brief5 >/dev/null
brief=$(cat "$REPO5/.factory/inspect-prompt.md")
check_contains "the brief limits blocks to real failures of this change" "Block only on a real failure that this change causes or makes worse" "$brief"
check_contains "the brief keeps security holes blocking" "any security hole it opens or widens, however hard to trigger" "$brief"

# 19. push: the gate pushes the work order's branch after its checks pass, and counts real pushes
REPO6="$T/push repo"
ORIGIN6="$T/push origin.git"
git init -q --bare "$ORIGIN6"
git init -q -b main "$REPO6"
git -C "$REPO6" config user.email "test@example.com"
git -C "$REPO6" config user.name "Test"
git -C "$REPO6" remote add origin "$ORIGIN6"
echo "1" > "$REPO6/x.txt"
git -C "$REPO6" add x.txt && git -C "$REPO6" commit -q -m "init"
git -C "$REPO6" push -q origin main
git -C "$REPO6" checkout -q -b feat/push
echo "2" >> "$REPO6/x.txt" && git -C "$REPO6" commit -qam "change"
ST6="$REPO6/.factory/state.json"
stamp6() { stamp "$REPO6"; }
review6() { bash "$GATE" record-review --root "$REPO6" --target impl --inline --provider codex --findings "$(findings)" --verdict "$1" >/dev/null 2>&1; }
push6() { bash "$GATE" push --root "$REPO6" 2>&1; }
remote6() { git -C "$ORIGIN6" rev-parse --verify -q refs/heads/feat/push || echo none; }

# 19a. Outside a work order push refuses and says what to do instead
out=$(push6); rc=$?
check "push without a work order refuses" "1" "$rc"
check_contains "no-order push names the fix" "Next: push with git push only if the user asked for it" "$out"

# 19b. init writes version 2
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 >/dev/null
check "init writes version 2" "2" "$(jq -r '.version' "$ST6")"

# 19c. local-only and plan-only orders refuse to push
for m in local-only plan-only; do
  bash "$GATE" clean --root "$REPO6"
  bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 --mode "$m" >/dev/null
  stamp6; review6 clean
  out=$(push6); rc=$?
  check "push refuses in $m mode" "1" "$rc"
  check_contains "$m refusal names the mode" "mode is $m" "$out"
  check_contains "$m refusal names the fix" "Next: ask the user before publishing" "$out"
done
check "refused pushes reach no remote" "none" "$(remote6)"

# 19d. A different branch than the work order's refuses
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 >/dev/null
git -C "$REPO6" checkout -q -b feat/other
stamp6; review6 clean
out=$(push6); rc=$?
check "push on another branch refuses" "1" "$rc"
check_contains "branch refusal names the fix" "Next: git switch feat/push" "$out"
git -C "$REPO6" checkout -q feat/push
git -C "$REPO6" branch -q -D feat/other

# 19e. A stale stamp refuses
bash "$GATE" stamp-fail --root "$REPO6" >/dev/null
review6 clean
out=$(push6); rc=$?
check "push with a stale stamp refuses" "1" "$rc"
check_contains "stale-stamp refusal names the fix" "Next: run validation (procedures/08-validate.md)" "$out"

# 19f. No review, a blocked review, or a review of an older commit refuses
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 >/dev/null
stamp6
out=$(push6); rc=$?
check "push with no recorded review refuses" "1" "$rc"
check_contains "no-review refusal names brief" "Next: run \"$GATE\" brief --root" "$out"
check_contains "no-review refusal names record-review" "record-review" "$out"
review6 blocked
out=$(push6); rc=$?
check "push after a blocked review refuses" "1" "$rc"
check_contains "blocked refusal names the verdict" "latest impl review is blocked" "$out"
review6 clean
echo "3" >> "$REPO6/x.txt" && git -C "$REPO6" commit -qam "after review"
stamp6
out=$(push6); rc=$?
check "push after a review of an older commit refuses" "1" "$rc"
check_contains "older-review refusal names the commit" "not the current HEAD" "$out"
check_contains "older-review refusal names the fix" "brief --root" "$out"

# 19g. Blocked past the review budget refuses with the Andon line
review6 blocked; review6 blocked
out=$(push6); rc=$?
check "push past the review budget refuses" "1" "$rc"
check_contains "past-budget refusal is the Andon line" "Next: stop and escalate to the user" "$out"

# 19h. Clean review at HEAD, fresh stamp: push succeeds, is counted and recorded
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 >/dev/null
stamp6; review6 clean
out=$(push6); rc=$?
check "push with every check met exits 0" "0" "$rc"
check "push reaches the remote at HEAD" "$(git -C "$REPO6" rev-parse HEAD)" "$(remote6)"
check "push sets the upstream" "origin/feat/push" "$(git -C "$REPO6" rev-parse --abbrev-ref '@{u}')"
check "push is counted" "1" "$(jq -r '.push_count' "$ST6")"
check "push records last_pushed" "$(git -C "$REPO6" rev-parse HEAD)" "$(jq -r '.last_pushed' "$ST6")"
check_contains "push prints a confirmation" "push: pushed" "$out"

# 19i. A failed git push is not counted and names the fix
git -C "$REPO6" remote set-url origin "$T/no such origin.git"
echo "4" >> "$REPO6/x.txt" && git -C "$REPO6" commit -qam "more"
stamp6; review6 clean
out=$(push6); rc=$?
check "failed git push exits 1" "1" "$rc"
check_contains "failed push names the fix" "Next: fix the cause shown above, then run" "$out"
check "failed push is not counted" "1" "$(jq -r '.push_count' "$ST6")"
git -C "$REPO6" remote set-url origin "$ORIGIN6"

# 19i2. A push made without the gate is noted by status, next and session-start, until the gate pushes
notes6() { FACTORY_TEST_OFFLINE=1 bash "$GATE" "$1" --root "$REPO6" | jq -r '.notes[]'; }
card6() { jq -n --arg cwd "$REPO6" '{cwd:$cwd,hook_event_name:"SessionStart"}' | bash "$CLAUDE_HOOK" | jq -r '.hookSpecificOutput.additionalContext'; }
check "no note while origin has only what the gate pushed" "" "$(notes6 status)$(notes6 next)$(card6 | grep '^Note: origin')"
git -C "$REPO6" push -q origin feat/push
raw6=$(git -C "$REPO6" rev-parse HEAD)
for where6 in status next; do
  check_contains "$where6 notes a raw push" "Note: origin/feat/push is at ${raw6:0:12}, which the gate did not push (its checks and the push count did not apply). Next: run \"$GATE\" push --root" "$(notes6 "$where6")"
done
check_contains "session-start notes a raw push" "Note: origin/feat/push is at ${raw6:0:12}" "$(card6)"
push6 >/dev/null
check "the gate's own push clears the note" "" "$(notes6 next)"
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Adopt" --stakes standard --tier 2 --mode local-only >/dev/null
check "a branch that was on origin before the order is not a raw push" "" "$(notes6 next)"
git -C "$REPO6" commit -q --allow-empty -m "raw" && git -C "$REPO6" push -q origin feat/push
check_contains "the first raw push of an order is noted" "which the gate did not push" "$(notes6 next)"
check_contains "in a mode that publishes nothing the note names the user" "Next: tell the user; mode is local-only, which asked for nothing to be published" "$(notes6 next)"
jq 'del(.origin_at_start)' "$ST6" > "$ST6.tmp" && mv "$ST6.tmp" "$ST6"
check "an order from before the notes, never pushed by the gate, is not guessed about" "" "$(notes6 next)"
bash "$GATE" clean --root "$REPO6"

# 19i3. next says what blocks the publishing step it leads to, in the words push would use
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 >/dev/null
blocked6() { bash "$GATE" next --root "$REPO6" | jq -r '.blocked_by | if type == "array" then .[] else "not a list" end'; }
check "blocked_by is empty before the publishing steps" "" "$(blocked6)"
bash "$GATE" advance --root "$REPO6" --step inspect >/dev/null
check_contains "blocked_by names a stale stamp and its fix" "Next: run validation (procedures/08-validate.md)" "$(blocked6)"
stamp6
check_contains "blocked_by names a missing review" "Factory: no implementation review is recorded" "$(blocked6)"
check_contains "blocked_by names the review's fix" "Next: run \"$GATE\" brief --root" "$(blocked6)"
review6 clean
check "blocked_by is empty once push would run" "" "$(blocked6)"
jq '.push_count = .max_pushes' "$ST6" > "$ST6.tmp" && mv "$ST6.tmp" "$ST6"
check_contains "blocked_by names a used-up push budget" "Factory: the push budget is used up (6 of 6 pushes)" "$(blocked6)"
jq --arg h "$(git -C "$REPO6" rev-parse HEAD)" '.last_pushed = $h' "$ST6" > "$ST6.tmp" && mv "$ST6.tmp" "$ST6"
check "a used-up push budget blocks nothing once HEAD is pushed" "" "$(blocked6)"
bash "$GATE" advance --root "$REPO6" --step pack >/dev/null
bash "$GATE" stamp-fail --root "$REPO6" >/dev/null
check_contains "blocked_by also covers the publishing step under way" "Factory: the validation stamp does not match this tree" "$(blocked6)"
check "outside a work order next has empty lists" "[] []" "$(bash "$GATE" next --root "$NO_FACT" | jq -c '.blocked_by,.notes' | tr '\n' ' ' | sed 's/ $//')"
stamp6; review6 clean

# 19j. The push budget refuses once reached
jq '.push_count = .max_pushes' "$ST6" > "$ST6.tmp" && mv "$ST6.tmp" "$ST6"
out=$(push6); rc=$?
check "push at the budget refuses" "1" "$rc"
check_contains "budget refusal names the fix" "Next: stop and escalate to the user" "$out"

# 19k. Orders written before version 2 skip the review check
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 >/dev/null
jq '.version = 1' "$ST6" > "$ST6.tmp" && mv "$ST6.tmp" "$ST6"
stamp6
out=$(push6); rc=$?
check "version 1 order pushes without a recorded review" "0" "$rc"
check "version 1 push reaches the remote" "$(git -C "$REPO6" rev-parse HEAD)" "$(remote6)"

# 20. push --force-with-lease: publishes a deliberate rebase, never over commits this branch has not had
force6() { bash "$GATE" push --root "$REPO6" --force-with-lease 2>&1; }
# Rewrites the order's commits on top of a new base commit, as a rebase onto a moved main does.
rebase6() {
  git -C "$REPO6" checkout -q main
  echo "$1" > "$REPO6/base-$1.txt" && git -C "$REPO6" add "base-$1.txt" && git -C "$REPO6" commit -q -m "base $1"
  git -C "$REPO6" checkout -q feat/push && git -C "$REPO6" rebase -q main 2>/dev/null
}
git -C "$ORIGIN6" symbolic-ref HEAD refs/heads/main
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 --base main >/dev/null
rebase6 one
stamp6; review6 clean

# 20a. Without the flag a rebased branch still refuses, and the refusal names the flag
before6=$(remote6)
out=$(push6); rc=$?
check "plain push after a rebase refuses" "1" "$rc"
check_contains "diverged refusal names the flag" "Next: if you rebased feat/push on purpose, run \"$GATE\" push --root" "$out"
check_contains "diverged refusal spells the flag" "push --root \"$(git -C "$REPO6" rev-parse --show-toplevel)\" --force-with-lease" "$out"
check "plain push after a rebase leaves the remote alone" "$before6" "$(remote6)"
check "plain push after a rebase is not counted" "0" "$(jq -r '.push_count' "$ST6")"

# 20b. There is no bare force
bash "$GATE" push --root "$REPO6" --force >/dev/null 2>&1
check "push --force is not a flag" "2" "$?"
check "push --force leaves the remote alone" "$before6" "$(remote6)"

# 20c. With the flag the rebased branch is published, counted and recorded
out=$(force6); rc=$?
check "push --force-with-lease after a rebase exits 0" "0" "$rc"
check "force push reaches the remote at HEAD" "$(git -C "$REPO6" rev-parse HEAD)" "$(remote6)"
check "force push is counted" "1" "$(jq -r '.push_count' "$ST6")"
check "force push records last_pushed" "$(git -C "$REPO6" rev-parse HEAD)" "$(jq -r '.last_pushed' "$ST6")"

# 20d. The flag skips none of the normal checks
rebase6 two
out=$(force6); rc=$?
check "force push with a stale stamp refuses" "1" "$rc"
check_contains "stale-stamp force refusal names the fix" "Next: run validation (procedures/08-validate.md)" "$out"
check_contains "stale-stamp force refusal keeps the flag" "--force-with-lease" "$out"
stamp6
out=$(force6); rc=$?
check "force push without a review at HEAD refuses" "1" "$rc"
check_contains "unreviewed force refusal names the fix" "Next: run \"$GATE\" brief --root" "$out"
review6 clean
jq '.push_count = .max_pushes' "$ST6" > "$ST6.tmp" && mv "$ST6.tmp" "$ST6"
out=$(force6); rc=$?
check "force push at the budget refuses" "1" "$rc"
check_contains "budget force refusal names the fix" "Next: stop and escalate to the user" "$out"
jq '.push_count = 1' "$ST6" > "$ST6.tmp" && mv "$ST6.tmp" "$ST6"

# 20e. A commit someone else pushed is never overwritten, whether or not it was fetched
CLONE6="$T/push clone"
git clone -q -b feat/push "$ORIGIN6" "$CLONE6"
git -C "$CLONE6" config user.email "other@example.com"
git -C "$CLONE6" config user.name "Other"
echo "theirs" > "$CLONE6/theirs.txt" && git -C "$CLONE6" add theirs.txt && git -C "$CLONE6" commit -q -m "theirs"
git -C "$CLONE6" push -q origin feat/push
theirs6=$(remote6)
out=$(force6); rc=$?
check "force push over an unfetched commit refuses" "1" "$rc"
check_contains "unfetched refusal names the fix" "Next: git fetch origin, then bring any commit on origin/feat/push that you do not have into feat/push" "$out"
check "unfetched commit survives" "$theirs6" "$(remote6)"
git -C "$REPO6" fetch -q origin
out=$(force6); rc=$?
check "force push over a fetched commit refuses" "1" "$rc"
check "fetched commit survives" "$theirs6" "$(remote6)"
check "refused force pushes are not counted" "1" "$(jq -r '.push_count' "$ST6")"

# 20f. The base branch is never force-pushed
git -C "$REPO6" checkout -q main
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 --base main >/dev/null
stamp6; review6 clean
mainremote6=$(git -C "$ORIGIN6" rev-parse refs/heads/main)
out=$(force6); rc=$?
check "force push of the base branch refuses" "1" "$rc"
check_contains "base-branch refusal names the fix" "Next: move the commits to a feature branch" "$out"
check "base branch on the remote is unchanged" "$mainremote6" "$(git -C "$ORIGIN6" rev-parse refs/heads/main)"
git -C "$REPO6" checkout -q feat/push

# 20g. Nor is the remote's default branch, even when nothing local says which one that is
bash "$GATE" clean --root "$REPO6"
bash "$GATE" init --root "$REPO6" --task "Push" --stakes standard --tier 2 --base main >/dev/null
git -C "$REPO6" reset -q --hard origin/feat/push
rebase6 three
stamp6; review6 clean
git -C "$ORIGIN6" symbolic-ref HEAD refs/heads/feat/push
before6=$(remote6)
out=$(force6); rc=$?
check "force push of the remote's default branch refuses" "1" "$rc"
check_contains "default-branch refusal names the fix" "Next: move the commits to a feature branch" "$out"
check "remote's default branch is unchanged" "$before6" "$(remote6)"
git -C "$REPO6" remote set-url origin "$T/no such origin.git"
out=$(force6); rc=$?
check "force push refuses when the default branch is unknown" "1" "$rc"
check_contains "unknown-default refusal says so" "could not ask origin for its default branch" "$out"
check_contains "unknown-default refusal names the fix" "Next: fix the cause shown above, then run \"$GATE\" push" "$out"
git -C "$REPO6" remote set-url origin "$ORIGIN6"
for head6 in detached missing; do
  git -C "$ORIGIN6" symbolic-ref HEAD refs/heads/no-such-branch
  [ "$head6" = "missing" ] || git -C "$ORIGIN6" update-ref --no-deref HEAD "$before6"
  out=$(force6); rc=$?
  check "force push refuses when origin's HEAD is $head6" "1" "$rc"
  check_contains "$head6 HEAD refusal names the fix" "Next: ask the user to set a default branch on origin, then run \"$GATE\" push" "$out"
  check "$head6 HEAD refusal leaves the remote alone" "$before6" "$(remote6)"
done
git -C "$ORIGIN6" symbolic-ref HEAD refs/heads/main
out=$(force6); rc=$?
check "the same force push succeeds on a branch that is not the default" "0" "$rc"

# 21. pr: opens or updates the pull request after its checks pass (gh is faked; git and the remote are real)
REPO7="$T/pr repo"
ORIGIN7="$T/pr origin.git"
git init -q --bare "$ORIGIN7"
git init -q -b main "$REPO7"
git -C "$REPO7" config user.email "test@example.com"
git -C "$REPO7" config user.name "Test"
git -C "$REPO7" remote add origin "$ORIGIN7"
echo "1" > "$REPO7/x.txt"
git -C "$REPO7" add x.txt && git -C "$REPO7" commit -q -m "init"
git -C "$REPO7" push -q origin main
git -C "$REPO7" checkout -q -b feat/pr
echo "2" >> "$REPO7/x.txt" && git -C "$REPO7" commit -qam "change"
ST7="$REPO7/.factory/state.json"
T7=$(cd "$T" && pwd -P)
BODY7="$T7/pr body.md"
printf '## Summary\n\n- x\n\n## Validation\n\nok\n\n## Inspection\n\nclean\n' > "$BODY7"

# The fake answers from files in $GH7 and logs each create/edit as one line of [bracketed] arguments.
GH7="$T/gh7"
mkdir -p "$GH7/bin" "$GH7/home"
printf '%s\n' '#!/bin/bash' \
  'echo "${GH_REPO-unset}" > "$GH7/repo_env"' \
  'case "$1 $2" in' \
  '  "api user") [ -s "$GH7/user" ] || { echo "HTTP 401: Bad credentials" >&2; exit 1; }; cat "$GH7/user" ;;' \
  '  "pr view") [ ! -s "$GH7/view_error" ] || { cat "$GH7/view_error" >&2; exit 1; }' \
  '    [ -s "$GH7/pr" ] || { echo "no pull requests found for branch \"feat/pr\"" >&2; exit 1; }; cat "$GH7/pr" ;;' \
  '  "pr create"|"pr edit") printf "[%s]" "$@" >> "$GH7/log"; echo >> "$GH7/log"' \
  '    [ ! -s "$GH7/write_error" ] || { cat "$GH7/write_error" >&2; exit 1; }' \
  '    echo "https://github.com/o/r/pull/41" ;;' \
  '  "pr checks") [ ! -s "$GH7/checks_error" ] || { cat "$GH7/checks_error" >&2; exit 1; }' \
  '    [ ! -e "$GH7/checks_silent" ] || exit 0' \
  '    [ -s "$GH7/checks" ] || { echo "no checks reported on the feat/merge branch" >&2; exit 1; }; cat "$GH7/checks" ;;' \
  '  "repo view") cat "$GH7/repo" ;;' \
  '  "pr ready") [ ! -s "$GH7/ready_error" ] || { cat "$GH7/ready_error" >&2; exit 1; }' \
  '    printf "[%s]" "$@" >> "$GH7/log"; echo >> "$GH7/log" ;;' \
  '  "pr merge") printf "[%s]" "$@" >> "$GH7/log"; echo >> "$GH7/log"' \
  '    mode=$(cat "$GH7/merge_mode" 2>/dev/null)' \
  '    case "$mode $*" in' \
  '      reject*) echo "GraphQL: Required status check is expected" >&2; exit 1 ;;' \
  '      requeue*) echo "! Pull request o/r#5 is already queued to merge" >&2; exit 1 ;;' \
  '      queue*--delete-branch*) echo "X Cannot use -d or --delete-branch when merge queue enabled" >&2; exit 1 ;;' \
  '      queue*) exit 0 ;;' \
  '      now_queued*) echo "! Pull request o/r#5 is already queued to merge" >&2; exit 0 ;;' \
  '      closed*) sed "s/OPEN/CLOSED/" "$GH7/pr" > "$GH7/pr.new" && mv "$GH7/pr.new" "$GH7/pr"; exit 0 ;;' \
  '      no_confirm*) echo "HTTP 502" > "$GH7/view_error" ;;' \
  '    esac' \
  '    sed "s/OPEN/MERGED/" "$GH7/pr" > "$GH7/pr.new" && mv "$GH7/pr.new" "$GH7/pr"' \
  '    [ "$mode" != late_error ] || { echo "failed to delete local branch" >&2; exit 1; } ;;' \
  '  *) echo "unexpected gh call: $*" >&2; exit 1 ;;' \
  'esac' > "$GH7/bin/gh"
chmod +x "$GH7/bin/gh"
export GH7
gh7_reset() {
  rm -f "$GH7"/pr "$GH7"/view_error "$GH7"/write_error "$GH7"/log "$GH7"/checks_error "$GH7"/checks_silent "$GH7"/ready_error "$GH7"/merge_mode
  echo "me" > "$GH7/user"
}
open_pr7() { printf '{"number":%s,"url":"https://github.com/o/r/pull/%s","state":"%s","author":{"login":"%s"}}\n' "$1" "$1" "$2" "$3" > "$GH7/pr"; }
gh7_log() { cat "$GH7/log" 2>/dev/null || echo none; }
pr7() { HOME="$GH7/home" PATH="$GH7/bin:$PATH" bash "$GATE" pr --root "$REPO7" "$@" 2>&1; }
init7() { bash "$GATE" clean --root "$REPO7"; bash "$GATE" init --root "$REPO7" --task "PR" --base main --tier 2 "$@" >/dev/null; }
stamp7() { stamp "$REPO7"; }
review7() { bash "$GATE" record-review --root "$REPO7" --target impl --inline --provider codex --findings "$(findings)" --verdict "$1" >/dev/null 2>&1; }
ready7() { stamp7; review7 clean; bash "$GATE" push --root "$REPO7" >/dev/null 2>&1; }
# Runs pr, expecting a refusal whose Next: contains $2 and that writes nothing to GitHub.
refuses7() {
  local desc="$1" next="$2" got code
  shift 2
  got=$(pr7 "$@"); code=$?
  check "pr refuses: $desc" "1" "$code"
  check_contains "pr names the fix: $desc" "$next" "$(printf '%s' "$got" | grep -o 'Next: .*')"
  check "pr writes nothing: $desc" "none" "$(gh7_log)"
}
gh7_reset

# 21a. Outside a work order
refuses7 "no work order" "Next: open the pull request with gh only if the user asked for it" --title "T" --body-file "$BODY7"

# 21b. Modes that publish nothing, another branch, a stale stamp, no clean review at HEAD
for m in local-only plan-only; do
  init7 --stakes standard --mode "$m"
  ready7
  refuses7 "$m mode" "Next: ask the user before publishing" --title "T" --body-file "$BODY7"
done
init7 --stakes standard --mode no-auto-ship
git -C "$REPO7" checkout -q -b feat/other7
refuses7 "another branch" "Next: git switch feat/pr" --title "T" --body-file "$BODY7"
git -C "$REPO7" checkout -q feat/pr
ready7
bash "$GATE" stamp-fail --root "$REPO7"
refuses7 "stale stamp" "Next: run validation (procedures/08-validate.md)" --title "T" --body-file "$BODY7"
stamp7
review7 blocked
refuses7 "blocked after the push" "Next: fix the blockers, validate, then run \"$GATE\" brief --root" --title "T" --body-file "$BODY7"

# 21c. HEAD was not pushed by push
echo "3" >> "$REPO7/x.txt" && git -C "$REPO7" commit -qam "more"
stamp7; review7 clean
refuses7 "HEAD not pushed" "Next: run \"$GATE\" push --root" --title "T" --body-file "$BODY7"
ready7

# 21d. Body file and title
refuses7 "no body file" "Next: write the body to a file" --title "T"
refuses7 "missing body file" "Next: write the body to a file" --title "T" --body-file "$T/no such body.md"
for s in Summary Validation Inspection; do
  grep -vx "## $s" "$BODY7" > "$T7/partial.md"
  refuses7 "body without ## $s" "Next: add ## $s to $T7/partial.md" --title "T" --body-file "$T7/partial.md"
done
printf 'See ## Summary, ## Validation and ## Inspection\n### Summary\n' > "$T7/partial.md"
refuses7 "sections named but not headings" "Next: add ## Summary, ## Validation, ## Inspection to" --title "T" --body-file "$T7/partial.md"
refuses7 "no title for a new PR" "--title '<title>'" --body-file "$BODY7"

# 21e. Someone else's PR, and lookups that fail, are never treated as "no PR" or "mine"
open_pr7 7 OPEN someone-else
refuses7 "foreign PR" "Next: ask the user before touching it" --title "T" --body-file "$BODY7"
open_pr7 7 OPEN me; : > "$GH7/user"
refuses7 "unknown gh user" "Next: run gh auth status" --title "T" --body-file "$BODY7"
gh7_reset; echo "error connecting to api.github.com" > "$GH7/view_error"
refuses7 "PR lookup failed" "Next: fix the cause shown above" --title "T" --body-file "$BODY7"
gh7_reset; echo '{"number":"7abc","state":"OPEN","author":{"login":"me"}}' > "$GH7/pr"
refuses7 "a PR number that is not a number" "Next: fix the cause shown above, then run \"$GATE\" pr --root" --title "T" --body-file "$BODY7"
echo '{"number":7,"state":"OPEN","author":"me"}' > "$GH7/pr"
refuses7 "a PR author that is not an object" "Next: fix the cause shown above, then run \"$GATE\" pr --root" --title "T" --body-file "$BODY7"
gh7_reset

# 21f. no-auto-ship opens a draft against the order's base and records the number
out=$(pr7 --title "Add \"x\" & \$y" --body-file "$BODY7"); rc=$?
check "pr opens a pull request" "0" "$rc"
check "no-auto-ship opens a draft" "[pr][create][--base][main][--title][Add \"x\" & \$y][--body-file][$BODY7][--draft]" "$(gh7_log)"
check "pr records the number" "41" "$(jq -r '.pr_number' "$ST7")"
check_contains "pr prints the draft PR" "pr: opened draft PR 41 (https://github.com/o/r/pull/41)" "$out"

# 21g. An open PR is updated, keeping its title unless a new one is given
gh7_reset; open_pr7 7 OPEN me
out=$(pr7 --body-file "$BODY7"); rc=$?
check "pr updates an open PR" "0" "$rc"
check "update passes the body only" "[pr][edit][7][--body-file][$BODY7]" "$(gh7_log)"
check "update records the number" "7" "$(jq -r '.pr_number' "$ST7")"
check_contains "pr prints the updated PR" "pr: updated PR 7 (https://github.com/o/r/pull/7)" "$out"
rm -f "$GH7/log"
pr7 --title "New" --body-file "$BODY7" >/dev/null
check "update applies a given title" "[pr][edit][7][--body-file][$BODY7][--title][New]" "$(gh7_log)"

# 21m. The pull request text names what was removed or decided, whatever the body says
bash "$GATE" rethink --root "$REPO7" --about "old check" --next drop --user "drop it, we replaced that tool" >/dev/null
gh7_reset; open_pr7 7 OPEN me
pr7 --body-file "$BODY7" >/dev/null
sent=$(gh7_log | sed -n 's/.*\[--body-file\]\[\([^]]*\)\].*/\1/p')
check_contains "the body is kept" "## Validation" "$(cat "$sent" 2>/dev/null)"
check_contains "the user's words are added to it" "old check (drop, the user said: drop it, we replaced that tool" "$(cat "$sent" 2>/dev/null)"
rm -f "$REPO7/.factory/rethinks.json"

# 21h. A relative body path is read from the caller's directory, not the repository
rm -f "$GH7/log"
(cd "$T" && pr7 --body-file "pr body.md" >/dev/null)
check "relative body path resolves from the caller" "[pr][edit][7][--body-file][$BODY7]" "$(gh7_log)"

# 21i. A failed gh write is reported and records nothing
gh7_reset; echo "HTTP 502" > "$GH7/write_error"
jq 'del(.pr_number)' "$ST7" > "$ST7.tmp" && mv "$ST7.tmp" "$ST7"
out=$(pr7 --title "T" --body-file "$BODY7"); rc=$?
check "failed gh pr create exits 1" "1" "$rc"
check_contains "failed create shows gh's message" "HTTP 502" "$out"
check_contains "failed create names the fix" "Next: fix the cause shown above, then run" "$out"
open_pr7 7 OPEN me
out=$(pr7 --body-file "$BODY7"); rc=$?
check "failed gh pr edit exits 1" "1" "$rc"
check_contains "failed edit names the fix" "Next: fix the cause shown above, then run" "$out"
check "failed writes record no PR" "null" "$(jq -r '.pr_number' "$ST7")"

# 21j. A closed PR is not reused; the draft flag follows whether auto-ship is allowed
gh7_reset; open_pr7 7 CLOSED me
init7 --stakes standard; ready7
pr7 --title "T" --body-file "$BODY7" >/dev/null
check "auto-ship order opens a ready PR, not the closed one" "[pr][create][--base][main][--title][T][--body-file][$BODY7]" "$(gh7_log)"
gh7_reset
init7 --stakes high; ready7
pr7 --title "T" --body-file "$BODY7" >/dev/null
check_contains "high stakes opens a draft" "[--draft]" "$(gh7_log)"
gh7_reset
mkdir -p "$GH7/home/.agents" && echo '{"auto_ship":false}' > "$GH7/home/.agents/factory.json"
init7 --stakes standard; ready7
pr7 --title "T" --body-file "$BODY7" >/dev/null
check_contains "auto_ship false in config opens a draft" "[--draft]" "$(gh7_log)"
# An unreadable config could hold auto_ship false, so pr does not guess between a draft and a ready PR
rm -f "$GH7/log"; echo '{"auto_ship":false' > "$GH7/home/.agents/factory.json"
refuses7 "an unreadable config" "Next: ask the user to repair or remove $GH7/home/.agents/factory.json, then run \"$GATE\" pr --root" --title "T" --body-file "$BODY7"
echo '[]' > "$GH7/home/.agents/factory.json"
refuses7 "a config that is not an object" "Next: ask the user to repair or remove $GH7/home/.agents/factory.json" --title "T" --body-file "$BODY7"
open_pr7 7 OPEN me
pr7 --body-file "$BODY7" >/dev/null
check "updating an open PR needs no config" "[pr][edit][7][--body-file][$BODY7]" "$(gh7_log)"
rm -f "$GH7/home/.agents/factory.json"

# 21k. The command a refusal prints runs as printed, whatever the title holds
gh7_reset
bash "$GATE" stamp-fail --root "$REPO7"
out=$(cd "$T" && pr7 --title "It's \"x\" & \$y" --body-file "pr body.md")
next7=$(printf '%s' "$out" | sed 's/.*, then run //; s/\.$//')
stamp7
case "$next7" in
  "\"$GATE\" pr "*) (cd "$T" && HOME="$GH7/home" PATH="$GH7/bin:$PATH" bash -c "$next7" >/dev/null 2>&1) ;;
esac
check "printed pr command repeats the call" "[pr][create][--base][main][--title][It's \"x\" & \$y][--body-file][$BODY7]" "$(gh7_log)"

# 21l. GH_REPO in the environment does not redirect pr away from --root's repository
gh7_reset
GH_REPO=other/repo pr7 --title "T" --body-file "$BODY7" >/dev/null
check "pr ignores GH_REPO" "unset" "$(cat "$GH7/repo_env" 2>/dev/null)"

# 22. brief takes the merge base from origin/<base>, not from a local base branch that is behind it
REPO8="$T/base repo"
git clone -q "$ORIGIN7" "$REPO8" 2>/dev/null
git -C "$REPO8" config user.email "test@example.com"
git -C "$REPO8" config user.name "Test"
git -C "$REPO8" checkout -q -B main origin/main
old8=$(git -C "$REPO8" rev-parse HEAD)
git -C "$REPO8" checkout -q -b feat/base
echo "merged" > "$REPO8/merged.txt" && git -C "$REPO8" add merged.txt && git -C "$REPO8" commit -q -m "already merged upstream"
git -C "$REPO8" push -q origin feat/base:main && git -C "$REPO8" fetch -q origin
new8=$(git -C "$REPO8" rev-parse HEAD)
echo "mine" > "$REPO8/mine.txt" && git -C "$REPO8" add mine.txt && git -C "$REPO8" commit -q -m "mine"
bash "$GATE" init --root "$REPO8" --task "Base" --stakes standard --tier 2 --base main >/dev/null
brief8() { bash "$GATE" brief --root "$REPO8" --target impl 2>&1; }
line8() { grep "^$1: " "$REPO8/.factory/inspect-prompt.md"; }

out=$(brief8); rc=$?
check "brief with a stale local base exits 0" "0" "$rc"
check "brief takes the merge base from origin" "Merge base: $new8" "$(line8 "Merge base")"
check "brief names origin's base" "Base: origin/main" "$(line8 Base)"
check "brief prints no note when origin/<base> exists" "0" "$(printf '%s' "$out" | grep -c 'Note:')"

# 22b. Without origin/<base> brief falls back to the local branch and says so
git -C "$REPO8" update-ref -d refs/remotes/origin/main
out=$(brief8); rc=$?
check "brief without origin/<base> exits 0" "0" "$rc"
check "brief falls back to the local base" "Merge base: $old8" "$(line8 "Merge base")"
check "fallback brief names the local base" "Base: main" "$(line8 Base)"
check_contains "fallback says which branch it used" "Note: origin/main gives no merge base in this clone (missing or shallow), so the review range starts from the local main" "$out"
check_contains "fallback names the fix" "Next: git fetch origin, then run \"$GATE\" brief --root" "$out"

# 22c. With neither, the merge base is unknown and brief says so
git -C "$REPO8" branch -q -D main
out=$(brief8); rc=$?
check "brief with no base at all exits 0" "0" "$rc"
check "brief with no base has no merge base" "Merge base: unknown" "$(line8 "Merge base")"
check_contains "no-base note says so" "Note: neither origin/main nor main gives a merge base in this clone (missing or shallow), so the review range is unknown" "$out"
check_contains "no-base note names the fix" "Next: git fetch origin, then run \"$GATE\" brief --root" "$out"

# 23. status: a failed lookup is "unknown", never "no PR" or "mine"
status7() { HOME="$GH7/home" PATH="$GH7/bin:$PATH" bash "$GATE" status --root "$REPO7" --json 2>/dev/null; }
field7() { status7 | jq -c ".$1"; }
gh7_reset
check "no PR is not foreign" "false" "$(field7 foreign_pr)"
check "no PR has no lookup error" "null" "$(field7 pr_lookup_error)"
open_pr7 7 OPEN me
check "own PR is not foreign" "false" "$(field7 foreign_pr)"
open_pr7 7 OPEN someone-else
check "someone else's PR is foreign" "true" "$(field7 foreign_pr)"
: > "$GH7/user"
check "a PR with an unknown gh user is unknown" '"unknown"' "$(field7 foreign_pr)"
check_contains "unknown user names the fix" "gh auth status" "$(field7 pr_lookup_error)"
gh7_reset; echo "error connecting to api.github.com" > "$GH7/view_error"
check "a failed PR lookup is unknown" '"unknown"' "$(field7 foreign_pr)"
check "a failed PR lookup shows gh's message" '"error connecting to api.github.com"' "$(field7 pr_lookup_error)"
check "a failed PR lookup still prints the rest of status" '"feat/pr"' "$(field7 branch)"
gh7_reset
check "a skipped lookup is unknown" '"unknown"' "$(FACTORY_TEST_OFFLINE=1 status7 | jq -c .foreign_pr)"
open_pr7 '"7abc"' OPEN me
check "a malformed PR reply is unknown" '"unknown"' "$(field7 foreign_pr)"
gh7_reset
init7 --stakes standard
check "status allows auto-ship by default" "[true,null]" "$(status7 | jq -c '[.auto_ship_allowed,.config_error]')"
mkdir -p "$REPO7/.agents" && echo '{"auto_ship":false' > "$REPO7/.agents/factory.json"
check "status does not allow auto-ship on an unreadable config" "false" "$(field7 auto_ship_allowed)"
check_contains "status names the unreadable config" "/pr repo/.agents/factory.json is unreadable" "$(field7 config_error)"
rm -r "$REPO7/.agents"
# 23b. A pull request opened without the gate is noted by status, then by next and session-start without a lookup
next7() { bash "$GATE" next --root "$REPO7" | jq -r '.notes[]'; }
card7() { jq -n --arg cwd "$REPO7" '{cwd:$cwd,hook_event_name:"SessionStart"}' | bash "$CLAUDE_HOOK" | jq -r '.hookSpecificOutput.additionalContext'; }
gh7_reset; init7 --stakes standard; ready7
check "no pull request, no note" "" "$(status7 | jq -r '.notes[]')"
open_pr7 7 OPEN someone-else
check "someone else's PR gets no such note" "" "$(status7 | jq -r '.notes[]')"
open_pr7 7 OPEN me
check_contains "status notes a PR the gate did not open" "Note: PR 7 was not opened or updated by the gate (its body and draft rules did not apply). Next: write the body to a file, then run \"$GATE\" pr --root" "$(status7 | jq -r '.notes[]')"
check_contains "next repeats the PR note" "Note: PR 7 was not opened or updated by the gate" "$(next7)"
check_contains "session-start repeats the PR note" "Note: PR 7 was not opened or updated by the gate" "$(card7)"
echo "error connecting to api.github.com" > "$GH7/view_error"
status7 >/dev/null
check_contains "a failed lookup keeps the note" "Note: PR 7" "$(next7)"
rm "$GH7/view_error"
pr7 --body-file "$BODY7" >/dev/null
check "the gate's own pr clears the note" "" "$(status7 | jq -r '.notes[]')$(next7)"
open_pr7 8 OPEN me; status7 >/dev/null; open_pr7 8 CLOSED me; status7 >/dev/null
check "a raw PR that was closed again is not noted" "" "$(next7)"
gh7_reset
GH_REPO=other/repo status7 >/dev/null
check "status ignores GH_REPO" "unset" "$(cat "$GH7/repo_env")"
git -C "$REPO7" remote rename origin gone7 && git -C "$REPO7" remote remove gone7
echo "no git remotes found" > "$GH7/view_error"
check "a repository with no remote has no PR" "false" "$(field7 foreign_pr)"

# 24. merge: merges the order's pull request after fresh checks, then closes the order
REPO9="$T/merge repo"
ORIGIN9="$T/merge origin.git"
git init -q --bare "$ORIGIN9"
git init -q -b main "$REPO9"
git -C "$REPO9" config user.email "test@example.com"
git -C "$REPO9" config user.name "Test"
git -C "$REPO9" remote add origin "$ORIGIN9"
echo "1" > "$REPO9/x.txt"
git -C "$REPO9" add x.txt && git -C "$REPO9" commit -q -m "init"
git -C "$REPO9" push -q origin main
git -C "$REPO9" checkout -q -b feat/merge
echo "2" >> "$REPO9/x.txt" && git -C "$REPO9" commit -qam "change"
ST9="$REPO9/.factory/state.json"
ARCHIVE9="$REPO9/.git/factory-archive"
merge9() { HOME="$GH7/home" PATH="$GH7/bin:$PATH" bash "$GATE" merge --root "$REPO9" 2>&1; }
# The PR as GitHub reports it: number 5, mine, open, a draft, at the current HEAD. $1 is a jq edit.
pr9() {
  jq -n --arg h "$(git -C "$REPO9" rev-parse HEAD)" \
    '{number:5,url:"https://github.com/o/r/pull/5",state:"OPEN",isDraft:true,author:{login:"me"},headRefOid:$h,headRefName:"feat/merge",baseRefName:"main",mergeable:"MERGEABLE"}' \
    | jq -c "${1:-.}" > "$GH7/pr"
}
repo9() { jq -nc "{owner:{login:\"me\"},squashMergeAllowed:true,mergeCommitAllowed:true,rebaseMergeAllowed:true} | ${1:-.}" > "$GH7/repo"; }
# A validated, reviewed order with an open PR and green checks: every test changes one thing.
order9() {
  gh7_reset
  bash "$GATE" clean --root "$REPO9"
  bash "$GATE" init --root "$REPO9" --task "Merge" --base main --tier 2 --stakes standard "$@" >/dev/null
  stamp "$REPO9"
  review9 clean
  pr9; repo9
  echo '[{"name":"test","bucket":"pass"},{"name":"docs","bucket":"skipping"}]' > "$GH7/checks"
}
review9() { bash "$GATE" record-review --root "$REPO9" --target impl --inline --provider codex --findings "$(findings)" --verdict "$1" >/dev/null 2>&1; }
# Runs merge, expecting a refusal whose Next: contains $2, that changes nothing on GitHub or in the order.
refuses9() {
  local got code
  got=$(merge9); code=$?
  check "merge refuses: $1" "1" "$code"
  check_contains "merge names the fix: $1" "$2" "$(printf '%s' "$got" | grep -o 'Next: .*')"
  check "merge writes nothing: $1" "none" "$(gh7_log)"
}

# 24a. The order, its mode, stamp and review
bash "$GATE" clean --root "$REPO9"
gh7_reset
refuses9 "no work order" "Next: start a work order, which adopts the open pull request"
for m in local-only plan-only; do
  order9 --mode "$m"
  refuses9 "$m mode" "Next: ask the user before publishing"
done
order9; bash "$GATE" stamp-fail --root "$REPO9"
refuses9 "stale stamp" "Next: run validation (procedures/08-validate.md)"
order9; review9 blocked
refuses9 "latest review blocked" "Next: fix the blockers, validate, then run \"$GATE\" brief --root"

# 24b. The pull request
order9; rm "$GH7/pr"
refuses9 "no pull request" "Next: run \"$GATE\" pr --root"
order9; echo "error connecting to api.github.com" > "$GH7/view_error"
refuses9 "PR lookup failed" "Next: fix the cause shown above, then run \"$GATE\" merge --root"
order9; pr9 '.state="CLOSED"'
refuses9 "closed PR" "Next: ask the user whether to reopen it"
order9; pr9 '.author.login="someone-else"'
refuses9 "foreign PR" "Next: ask the user before touching it"
order9; : > "$GH7/user"
refuses9 "unknown gh user" "Next: run gh auth status"
order9; pr9 '.headRefOid="0123456789abcdef0123456789abcdef01234567"'
refuses9 "GitHub has another commit" "Next: run \"$GATE\" push --root"
order9; pr9 '.mergeable="CONFLICTING"'
refuses9 "conflicts" "Next: run git fetch origin and merge origin/main into feat/merge"

order9; pr9 '.baseRefName="release"'
refuses9 "retargeted to another base" "Next: ask the user which base is right; gh pr edit 5 --base main"

order9; pr9 '.headRefName="feat/elsewhere"'
refuses9 "the PR of another branch" "Next: run \"$GATE\" pr --root"
order9; pr9 '.mergeable=null'
refuses9 "no mergeable state" "Next: check PR 5 on GitHub"
order9; pr9 '.isDraft=null'
refuses9 "no draft state" "Next: check PR 5 on GitHub"
order9; pr9 '.number="5abc"'
refuses9 "a PR number that is not a number" "Next: fix the cause shown above, then run \"$GATE\" merge --root"
order9; pr9 '.author="me"'
refuses9 "a PR author that is not an object" "Next: fix the cause shown above, then run \"$GATE\" merge --root"
order9; echo '{broken' > "$ST9"
refuses9 "an unreadable order" "Next: ask the user to repair or remove"
order9; jq 'del(.base)' "$ST9" > "$ST9.tmp" && mv "$ST9.tmp" "$ST9"
refuses9 "an order without a base" "Next: ask the user to repair or remove"
order9; jq '.version = 2.5 | .reviews = []' "$ST9" > "$ST9.tmp" && mv "$ST9.tmp" "$ST9"
refuses9 "no review under an unexpected version" "Next: run \"$GATE\" brief --root"
order9; jq '.mode = ""' "$ST9" > "$ST9.tmp" && mv "$ST9.tmp" "$ST9"
refuses9 "an unknown mode" "Next: ask the user before publishing"

# 24c. Checks count as green only when at least one ran and all passed
order9; echo '[{"name":"test","bucket":"fail"},{"name":"lint","bucket":"pass"}]' > "$GH7/checks"
refuses9 "a failed check" "Next: fix test (procedures/10-pack.md, Step 4)"
order9; echo '[{"name":"test","bucket":"cancel"}]' > "$GH7/checks"
refuses9 "a cancelled check" "Next: fix test (procedures/10-pack.md, Step 4)"
order9; echo '[{"name":"test","bucket":"pending"},{"name":"lint","bucket":"pass"}]' > "$GH7/checks"
refuses9 "a pending check" "Next: wait for test to finish (gh pr checks 5 --watch)"
order9; echo '[{"name":"docs","bucket":"skipping"}]' > "$GH7/checks"
refuses9 "only skipped checks" "Next: wait for the checks to start"
order9; rm "$GH7/checks"; echo "HTTP 502" > "$GH7/checks_error"
refuses9 "checks lookup failed" "Next: fix the cause shown above"
order9; touch "$GH7/checks_silent"
refuses9 "checks that print nothing" "Next: run gh pr checks 5"
order9; echo '{"message":"Bad gateway"}' > "$GH7/checks"
refuses9 "checks that are not a list" "Next: run gh pr checks 5"
order9; echo '[{"name":"lint","bucket":"pass"},{"name":"","bucket":"fail"}]' > "$GH7/checks"
refuses9 "a failed check without a name" "Next: fix (unnamed)"
order9; echo '[{"name":"lint","bucket":"pass"},{"bucket":"cancel"}]' > "$GH7/checks"
refuses9 "a cancelled check without a name" "Next: fix (unnamed)"
order9; echo '[{"name":"lint","bucket":"pass"},{"name":null,"bucket":"pending"}]' > "$GH7/checks"
refuses9 "a pending check without a name" "Next: wait for (unnamed) to finish"
order9; echo '[{"name":"lint","bucket":"pass"},{"name":"odd"}]' > "$GH7/checks"
refuses9 "a check without a result" "Next: wait for odd to finish"
order9; echo '[{"name":"lint","bucket":"pass"},{"name":{"a":1},"bucket":"fail"}]' > "$GH7/checks"
refuses9 "a failed check whose name is not text" 'Next: fix {"a":1}'
order9; rm "$GH7/checks"; repo9 '.owner.login="some-org"'
refuses9 "no checks on a repository that is not yours" "Next: wait for the checks to start"
order9; repo9 '.squashMergeAllowed=false | .mergeCommitAllowed=false | .rebaseMergeAllowed=false'
refuses9 "no merge method" "Next: ask the user to allow a merge method"
for r in '{broken' '[]' '{"owner":"me","squashMergeAllowed":true}' ''; do
  order9; printf '%s' "$r" > "$GH7/repo"
  refuses9 "malformed repository settings '$r'" "Next: run gh repo view --json owner,squashMergeAllowed"
done

order9; echo "HTTP 403" > "$GH7/ready_error"
refuses9 "gh pr ready failed" "Next: fix the cause shown above"

# 24d. Every check met: readies the draft, merges pinned to HEAD, archives and closes the order
order9
head9=$(git -C "$REPO9" rev-parse HEAD)
out=$(merge9); rc=$?
check "merge exits 0" "0" "$rc"
check "merge readies the draft, then squash-merges the pinned HEAD" \
  "[pr][ready][5] [pr][merge][5][--squash][--match-head-commit][$head9][--delete-branch] " "$(gh7_log | tr '\n' ' ')"
check_contains "merge prints the merged PR" "merge: merged PR 5 (https://github.com/o/r/pull/5)" "$out"
check "merge closes the order" "no" "$([ -e "$REPO9/.factory" ] && echo yes || echo no)"
check "the archive records the merge" "1" "$(grep -l '"result": "merged"' "$ARCHIVE9"/*.md | wc -l | tr -d ' ')"
order9; pr9 '.isDraft=false'; repo9 '.squashMergeAllowed=false'
merge9 >/dev/null
check "merge commit is the second choice, and a ready PR is not readied again" \
  "[pr][merge][5][--merge][--match-head-commit][$head9][--delete-branch]" "$(gh7_log)"
order9; repo9 '.squashMergeAllowed=false | .mergeCommitAllowed=false'
merge9 >/dev/null
check_contains "rebase is the last choice" "[--rebase]" "$(gh7_log)"
order9; rm "$GH7/checks"
merge9 >/dev/null; rc=$?
check "your own repository without workflow files merges without checks" "0" "$rc"

mkdir -p "$REPO9/.github/workflows" && echo "on: push" > "$REPO9/.github/workflows/ci.yml"
git -C "$REPO9" add .github && git -C "$REPO9" commit -q -m "ci"
order9; rm "$GH7/checks"
refuses9 "no checks yet on your own repository with workflow files" "Next: wait for the checks to start"
git -C "$REPO9" reset -q --hard "$head9"
order9
(export GH_REPO=other/repo; merge9 >/dev/null)
check "merge ignores GH_REPO" "unset" "$(cat "$GH7/repo_env")"

# 24e. A rejected merge shows GitHub's message and keeps the order
order9; echo reject > "$GH7/merge_mode"
out=$(merge9); rc=$?
check "rejected merge exits 1" "1" "$rc"
check_contains "rejected merge shows GitHub's message" "Required status check is expected" "$out"
check_contains "rejected merge names the fix" "Next: fix that, then run \"$GATE\" merge --root" "$out"
check_contains "rejected merge says the draft is now ready" "PR 5 was a draft and is now ready for review (gh pr ready 5 --undo puts it back)" "$out"
check "rejected merge keeps the order" "yes" "$([ -f "$ST9" ] && echo yes || echo no)"

# 24f. gh can fail after the merge landed (branch cleanup): GitHub's state decides
order9; echo late_error > "$GH7/merge_mode"
out=$(merge9); rc=$?
check "a merge that landed counts even when gh then fails" "0" "$rc"
check "a landed merge closes the order" "no" "$([ -e "$REPO9/.factory" ] && echo yes || echo no)"

order9; echo closed > "$GH7/merge_mode"
out=$(merge9); rc=$?
check "a PR that ends up closed is not called queued" "1" "$rc"
check_contains "ended-up-closed names the fix" "Next: check PR 5 on GitHub" "$out"

# 24f2. The merge landed but could not be confirmed. A rerun closes the order while its branch shows
# where the work ended; without the branch it never guesses, whatever the traveler recorded.
order9; echo no_confirm > "$GH7/merge_mode"
out=$(merge9); rc=$?
check "an unconfirmed merge exits 1" "1" "$rc"
check_contains "an unconfirmed merge names the fix" "which only closes the order if it did" "$out"
check "an unconfirmed merge keeps the order" "yes" "$([ -f "$ST9" ] && echo yes || echo no)"
check "the PR number is recorded before merging" "5" "$(jq -r '.pr_number' "$ST9")"
rm -f "$GH7/view_error" "$GH7/log"
cp -R "$REPO9/.factory" "$T/unconfirmed order"
out=$(merge9); rc=$?
check "the rerun closes the order without merging again" "0 no none" \
  "$rc $([ -e "$REPO9/.factory" ] && echo yes || echo no) $(gh7_log)"
cp -R "$T/unconfirmed order" "$REPO9/.factory"
jq --arg h "$head9" '.last_pushed = $h' "$ST9" > "$ST9.tmp" && mv "$ST9.tmp" "$ST9"
echo "later" >> "$REPO9/x.txt" && git -C "$REPO9" commit -qam "later work on the order"
git -C "$REPO9" checkout -q main && git -C "$REPO9" branch -q -D feat/merge
refuses9 "a merged PR when the order's branch is gone" "Next: ask the user to confirm that PR 5 at $head9 holds all the work, then run \"$GATE\" archive --root"
check "the order survives: its branch is gone" "yes" "$([ -f "$ST9" ] && echo yes || echo no)"
check_contains "the branch-gone refusal names the PR and the commit" "PR 5 merged at ${head9:0:12}, but the local branch feat/merge is gone" "$(merge9)"
git -C "$REPO9" checkout -q -b feat/merge "$head9"

# 24g. A merge queue: queued without branch deletion, order kept until GitHub has merged it
order9; echo queue > "$GH7/merge_mode"
out=$(merge9); rc=$?
check "queueing exits 0" "0" "$rc"
check "the queue retry drops only the branch deletion" "[pr][merge][5][--squash][--match-head-commit][$head9]" "$(gh7_log | tail -1)"
check_contains "queueing says it is not merged yet" "merge: PR 5 is queued, not merged yet" "$out"
check_contains "queueing names the next step" "Next: when GitHub has merged it, run \"$GATE\" merge --root" "$out"
check "queueing is recorded" "queued" "$(jq -r '.merge.result' "$ST9")"
echo requeue > "$GH7/merge_mode"
out=$(merge9); rc=$?
check "merge while still queued is not a rejection" "0" "$rc"
check_contains "merge while still queued says so" "merge: PR 5 is queued, not merged yet" "$out"
echo now_queued > "$GH7/merge_mode"
out=$(merge9); rc=$?
check "current gh reports an already queued PR with exit 0" "0" "$rc"
check_contains "that is queued too" "merge: PR 5 is queued, not merged yet" "$out"
pr9 '.state="MERGED"'; rm -f "$GH7/log"
out=$(merge9); rc=$?
check "merge after the queue finished closes the order" "0 no none" \
  "$rc $([ -e "$REPO9/.factory" ] && echo yes || echo no) $(gh7_log)"

# 24h. A merged PR does not close an order whose branch has later commits
order9; pr9 '.state="MERGED" | .headRefOid="0123456789abcdef0123456789abcdef01234567"'
refuses9 "later commits than the merged PR" "Next: run \"$GATE\" pr --root"
check "later commits keep the order" "yes" "$([ -f "$ST9" ] && echo yes || echo no)"
order9; pr9 '.state="MERGED" | .baseRefName="release"'
refuses9 "a PR merged into another base" "Next: ask the user whether PR 5 at $head9 belongs in release"
check "a merge into another base keeps the order" "yes" "$([ -f "$ST9" ] && echo yes || echo no)"

# 24h2. Only the order's own merged PR closes it
keeps9() { check "the order survives: $1" "yes" "$([ -f "$ST9" ] && echo yes || echo no)"; }
order9
git -C "$REPO9" checkout -q -b feat/other9
pr9 '.number=99 | .state="MERGED" | .headRefName="feat/other9" | .author.login="someone-else"'
refuses9 "a merged PR of another branch" "Next: run \"$GATE\" pr --root"
keeps9 "a merged PR of another branch"
pr9 '.state="MERGED" | .author.login="someone-else"'
refuses9 "someone else's merged PR" "Next: ask the user before touching it"
keeps9 "someone else's merged PR"
git -C "$REPO9" branch -q -D feat/merge
pr9 '.state="MERGED" | .headRefOid=null'
refuses9 "a merged PR without a commit" "Next: check PR 5 on GitHub"
keeps9 "a merged PR without a commit"
pr9 '.state="MERGED"'
refuses9 "a merged PR that nothing local can confirm" "Next: ask the user to confirm that PR 5 at $head9 holds all the work"
keeps9 "a merged PR that nothing local can confirm"
pr9 '.state="MERGED" | .baseRefName="release"'
refuses9 "a PR merged into another base, its branch gone" "Next: ask the user whether PR 5 at $head9 belongs in release"
git -C "$REPO9" checkout -q -b feat/merge && git -C "$REPO9" branch -q -D feat/other9

# 24h3. A merge made without the gate is noted at archive; the gate's own merge is not
archive9() { HOME="$GH7/home" PATH="$GH7/bin:$PATH" bash "$GATE" archive --root "$REPO9" 2>"$T/archive.err"; }
order9
dest=$(archive9)
check "an open PR gives no merge note" "" "$(cat "$T/archive.err")$(grep '^Note:' "$dest")"
pr9 '.state="MERGED"'
dest=$(archive9); rc=$?
rawnote9="Note: PR 5 merged at ${head9:0:12} without the gate's merge (its checks and approval ask did not apply). Next: nothing to undo here; mention it in the report and in /kaizen."
check "archive still succeeds after a raw merge" "0 yes" "$rc $([ -s "$dest" ] && echo yes || echo no)"
check "archive prints the raw merge note" "$rawnote9" "$(cat "$T/archive.err")"
check "the archive file keeps the raw merge note" "$rawnote9" "$(grep '^Note:' "$dest")"
pr9 '.state="MERGED" | .headRefOid="0123456789abcdef0123456789abcdef01234567"'
archive9 >/dev/null
check "an older merged PR of the same branch name is not taken for this order's" "" "$(cat "$T/archive.err")"
jq '.pr_number = 5' "$ST9" > "$ST9.tmp" && mv "$ST9.tmp" "$ST9"
archive9 >/dev/null
check_contains "the order's recorded PR counts at any commit" "Note: PR 5 merged at 0123456789ab without the gate's merge" "$(cat "$T/archive.err")"
echo "HTTP 502" > "$GH7/view_error"
dest=$(archive9); rc=$?
check "archive does not need the lookup" "0 yes" "$rc $([ -s "$dest" ] && echo yes || echo no)"
check_contains "a failed lookup is said, not hidden" "Note: could not check how PR 5 was merged (HTTP 502). Next: check it on GitHub." "$(cat "$T/archive.err")"
order9; echo "HTTP 403" > "$GH7/ready_error"
merge9 >/dev/null
check "a failed gh pr ready is recorded as a merge that did not happen" "rejected" "$(jq -r '.merge.result' "$ST9")"
pr9 '.state="MERGED"'
archive9 >/dev/null
check "an outside merge after a failed gh pr ready is noted" "$rawnote9" "$(cat "$T/archive.err")"
order9; pr9 '.state="MERGED"'
out=$(merge9); rc=$?
check "merge closes an order whose PR was merged without it" "0 no" "$rc $([ -e "$REPO9/.factory" ] && echo yes || echo no)"
check_contains "and says the merge was not its own" "$rawnote9" "$out"
order9
out=$(merge9)
check_not_contains "the gate's own merge gets no such note" "without the gate's merge" "$out"

# 24i. The hook asks before the gate's own merge when a person has to approve it
# A guard rail for ordinary invocations: when it cannot tell, it asks. Runs each command through all three shims.
AUTO9="$T/auto repo"; HIGH9="$T/high repo"
for r in "$AUTO9" "$HIGH9"; do
  git init -q -b main "$r"
  git -C "$r" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m init
done
bash "$GATE" init --root "$AUTO9" --task "Auto" --stakes standard --tier 2 >/dev/null
bash "$GATE" init --root "$HIGH9" --task "High" --stakes high --tier 4 >/dev/null
hooks9() { HOME="$GH7/home" hooks "$T" "$1"; }
asks9() { check "asks: $1" "ask force_ask 2" "$(hooks9 "$2")"; }
# For section 24k: decision $3 for raw merge command $4 run from directory $2.
rawmerge9() { check "raw merge, $1: $4" "$3" "$(HOME="$GH7/home" hooks "$2" "$4")"; }
denied9() { rawmerge9 "$1" "$2" "exit2 deny 2" "$3"; }
passes9() { check "does not ask: $1" "allow allow 0" "$(hooks9 "$2")"; }
rm -f "$GH7/home/.agents/factory.json"

passes9 "an order that may auto-ship" "\"$GATE\" merge --root \"$AUTO9\""
passes9 "the same through bash, with a redirect after" "bash '$GATE' merge --root '$AUTO9' 2>&1 | tail -5"
asks9 "high stakes" "\"$GATE\" merge --root \"$HIGH9\""
asks9 "a quoted subcommand" "\"$GATE\" \"merge\" --root \"$HIGH9\""
asks9 "a single-quoted subcommand" "\"$GATE\" 'merge' --root \"$HIGH9\""
asks9 "a redirection before the subcommand" "\"$GATE\" </dev/null merge --root \"$HIGH9\""
asks9 "a spaced redirection before the subcommand" "\"$GATE\" 2> /dev/null merge --root \"$HIGH9\""
asks9 "a split-quoted script path" "GATE=x; \"\${GATE%sh}\"sh merge --root \"$HIGH9\""
asks9 "a variable set in the same command" "G=\"$GATE\"; bash \"\$G\" merge --root \"$HIGH9\""
asks9 "a variable set earlier" "\"\$GATE\" merge --root \"$HIGH9\""
asks9 "a variable without --root" "\"\$GATE\" merge"
asks9 "a command substitution as the script" "\"\$(cat gate-path)\" merge --root \"$HIGH9\""
asks9 "a line continuation" "$(printf '"%s" \\\n  merge \\\n  --root "%s"' "$GATE" "$HIGH9")"
asks9 "a chain" "cd \"$T\" && \"$GATE\" merge --root \"$HIGH9\""
asks9 "a merge without --root" "\"$GATE\" merge"
asks9 "a merge next to another command's --root" "\"$GATE\" status --root \"$AUTO9\" && \"$GATE\" merge"
asks9 "a --root that is a variable" "\"$GATE\" merge --root \"\$PWD\""
asks9 "a --root that is a substitution" "\"$GATE\" merge --root \"\$(pwd)\""
asks9 "a relative --root" "\"$GATE\" merge --root ."
asks9 "a --root with no order" "\"$GATE\" merge --root \"$T\""
asks9 "a --root of adjacent quoted segments" "\"$GATE\" merge --root \"$AUTO9\"/../\"high repo\""
asks9 "a --root of mixed segments" "\"$GATE\" merge --root $T/\"auto repo/../high repo\""
asks9 "a second --root" "\"$GATE\" merge --root \"$AUTO9\" --root \"$HIGH9\""
asks9 "a quoted second --root" "\"$GATE\" merge --root \"$AUTO9\" --\"root\" \"$HIGH9\""
asks9 "GIT_DIR and GIT_WORK_TREE set" "GIT_DIR=\"$HIGH9/.git\" GIT_WORK_TREE=\"$HIGH9\" \"$GATE\" merge --root \"$AUTO9\""
asks9 "a command that only mentions it" "echo run factory-gate.sh merge later"
passes9 "other gate commands" "\"$GATE\" status --root \"$HIGH9\" && git merge-base main HEAD"
passes9 "a gate command whose text says merge" "\"$GATE\" advance --root \"$HIGH9\" --step \"gate merge command\""
passes9 "a plain git merge" "git -C \"\$R\" merge main && git merge \"\$BRANCH\""

echo '{"auto_ship":false}' > "$GH7/home/.agents/factory.json"
asks9 "auto_ship off" "\"$GATE\" merge --root \"$AUTO9\""
echo '{"auto_ship_max_stakes":"low"}' > "$GH7/home/.agents/factory.json"
asks9 "stakes above the auto_ship cap" "\"$GATE\" merge --root \"$AUTO9\""
echo '{"auto_ship":false' > "$GH7/home/.agents/factory.json"
asks9 "an unreadable config" "\"$GATE\" merge --root \"$AUTO9\""
stamp "$AUTO9"
denied9 "an unreadable config" "$AUTO9" "gh pr merge 5"
check_contains "the denial on an unreadable config names the gate's merge, which asks" "Next: run '$GATE' merge --root" \
  "$(claude_pre "$AUTO9" "gh pr merge 5" 2>&1)"
rm "$GH7/home/.agents/factory.json"
jq '.mode = "no-auto-ship"' "$AUTO9/.factory/state.json" > "$T/auto.json" && mv "$T/auto.json" "$AUTO9/.factory/state.json"
asks9 "no-auto-ship mode" "\"$GATE\" merge --root \"$AUTO9\""
echo '{broken' > "$AUTO9/.factory/state.json"
asks9 "an unreadable order" "\"$GATE\" merge --root \"$AUTO9\""
out=$(codex_pre "$T" "\"$GATE\" merge --root \"$HIGH9\"" 2>&1)
check_contains "the reason names the next step" "Next: approve it, or have the user run the command in their own terminal" "$out"

# 24k. Inside a work order a raw merge is denied on every harness, and the message says what to run instead.
# With no order in the hook's directory it passes: the owner's decision, which includes the way around it below.
RAW9="$T/raw repo"
git init -q -b main "$RAW9"
git -C "$RAW9" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m init
bash "$GATE" init --root "$RAW9" --task "Raw" --stakes standard --tier 2 >/dev/null
RAW9_ROOT=$(git -C "$RAW9" rev-parse --show-toplevel)
RAW9_MERGE="'$GATE' merge --root '$RAW9_ROOT'"
# The denial of command $1 in $RAW9 (default: a plain merge), checked to be one line and the same on every harness.
denial9() {
  local cmd="${1:-gh pr merge 5}" reason
  reason=$(claude_pre "$RAW9" "$cmd" 2>&1)
  [ "$(printf '%s\n' "$reason" | wc -l | tr -d ' ')" = "1" ] || reason="NOT ONE LINE: $reason"
  [ "$reason" = "$(codex_pre "$RAW9" "$cmd" 2>&1)" ] || reason="CODEX DIFFERS: $reason"
  [ "$reason" = "$(agy_pre "$RAW9" "$cmd" | jq -r .reason)" ] || reason="ANTIGRAVITY DIFFERS: $reason"
  printf '%s' "$reason"
}
mode9() { jq --arg m "$1" '.mode = $m' "$RAW9/.factory/state.json" > "$T/raw.json" && mv "$T/raw.json" "$RAW9/.factory/state.json"; }
MIXED9="\"$GATE\" merge --root \"$HIGH9\"; gh pr merge 5"
BY_HAND9="stop and give the user this command to run in their own terminal: (cd '$RAW9_ROOT' && gh pr merge <number>)"

for c in "gh pr merge 5 --squash" "gh api -X PUT repos/o/r/pulls/5/merge" "cd \"$NO_FACT\" && gh pr merge 5" "$MIXED9"; do
  denied9 "stale stamp" "$RAW9" "$c"
done
rawmerge9 "not a merge, stale stamp" "$RAW9" "allow allow 0" "gh pr view 5 && git push"
out=$(denial9)
check_contains "the stale-stamp denial says why" "Factory: this command holds a raw pull request merge (the validation stamp of the work order here is stale, and only validated code is merged). Next: " "$out"
check_contains "the stale-stamp denial names both steps" "Next: run validation (procedures/08-validate.md), then run $RAW9_MERGE, which merges only this work order's pull request. " "$out"
check_contains "the stale-stamp denial names the way out when the gate cannot merge it" "$BY_HAND9" "$out"
check_not_contains "a denial never leaks the bypass env var" "FACTORY_SKIP_GATE" "$out"
stamp "$RAW9"
stamp "$HIGH9"

denied9 "an order that may auto-ship" "$RAW9" "gh pr merge 5 --squash"
mkdir "$RAW9/sub"
denied9 "a subdirectory of the order's repository" "$RAW9/sub" "gh pr merge 5"
denied9 "a gate merge that would ask, then a raw one" "$HIGH9" "$MIXED9"
rawmerge9 "no work order, a gate merge that asks, then a raw one" "$NO_FACT" "ask force_ask 2" "$MIXED9"
for c in '{"auto_ship":false}' '{"auto_ship_max_stakes":"low"}'; do
  echo "$c" > "$GH7/home/.agents/factory.json"
  denied9 "config $c" "$RAW9" "gh pr merge 5"
done
rm "$GH7/home/.agents/factory.json"
while IFS= read -r c; do
  rawmerge9 "no work order" "$NO_FACT" "allow allow 0" "$c"
  denied9 "high stakes" "$HIGH9" "$c"
done < <(printf '%s\n' 'gh pr merge' '"gh" pr '"'merge'"' 5' '/usr/local/bin/gh pr merge 5' 'GH_TOKEN="a b" gh pr merge 5' \
  'yes | gh pr merge 5' 'git push&&gh pr merge 5' 'for n in 1 2; do gh pr merge $n; done' 'out=$(gh pr merge 5 2>&1)' \
  'gh pr merge 5 --subject "fix: a; b | c"' 'gh api -X PUT repos/o/r/pulls/5/merge' 'gh api "repos/o/r/pulls/$N/merge" --method PUT' \
  'gh api -X PUT -f commit_title="fix: a; b" repos/o/r/pulls/5/merge' 'gh api -X PUT -f commit_title="a | b" repos/o/r/pulls/5/merge' \
  'gh api -X PUT -f commit_title="a & b" repos/o/r/pulls/5/merge')
denied9 "a line break in a value" "$HIGH9" "$(printf 'gh api -X PUT -f commit_message="line1\nline2" repos/o/r/pulls/5/merge')"
denied9 "a continued line" "$HIGH9" "$(printf 'git fetch\ngh pr \\\n  merge 5')"

out=$(denial9)
check_contains "the denial says why" "Factory: this command holds a raw pull request merge (it skips the checks of the work order here). Next: " "$out"
check_contains "the denial names the gate's merge" "Next: run $RAW9_MERGE, which merges only this work order's pull request. " "$out"
check_contains "the denial says when the gate cannot merge it, and what to do then" \
  "If you meant another pull request, or the gate refuses because it is someone else's or because the repository has no checks that could pass, $BY_HAND9" "$out"
check_contains "the denial covers a mere mention" "If the command only mentions a merge, put that text in a file." "$out"
for m in local-only plan-only; do
  mode9 "$m"
  denied9 "mode $m" "$RAW9" "gh pr merge 5"
  check_contains "the denial in $m mode sends the agent to the user first" \
    "(mode is $m: the user asked for nothing to be published). Next: ask the user before publishing; if they agree, start a new order with --mode no-auto-ship, then run $RAW9_MERGE." "$(denial9)"
done
mode9 no-auto-ship
denied9 "mode no-auto-ship" "$RAW9" "gh pr merge 5"
check_contains "the denial in no-auto-ship mode names the gate's merge" "Next: run $RAW9_MERGE, which merges only this work order's pull request. " "$(denial9)"
mode9 full

# The hook reads no paths. A command that may be aimed at another repository gets a message that covers both readings.
while IFS= read -r c; do
  denied9 "maybe another repository" "$RAW9" "$c"
  rawmerge9 "no work order, maybe another repository" "$NO_FACT" "allow allow 0" "$c"
done < <(printf '%s\n' "cd \"$HIGH9\" && gh pr merge 5" "cd $T/\"high repo\" && gh pr merge 5" "cd \"$RAW9\"/../\"high repo\" && gh pr merge 5" \
  "cd .. && cd 'high repo' && gh pr merge 5" "cd ../high\\ repo; gh pr merge 5" 'cd "$DIR" && gh pr merge 5' "(cd \"$HIGH9\"; gh pr merge 5)" \
  "pushd \"$HIGH9\" && gh pr merge 5" 'gh -R o/r pr merge 5' 'gh pr -R o/r merge 5' 'gh pr merge 5 -Ro/r' 'gh pr merge 5 -sR o/r' \
  'gh pr merge 5 --repo=o/r' 'GH_REPO=o/r gh pr merge 5' "GIT_DIR=\"$HIGH9/.git\" gh pr merge 5" 'GIT_WORK_TREE=/x gh pr merge 5' 'git -C /x fetch; gh pr merge 5')
for c in 'gh api -X PUT repos/o/r/pulls/5/merge' 'gh pr merge https://github.com/o/r/pull/5 --squash' 'cd /x && gh pr merge 5'; do
  check_contains "a command that names its repository or directory gets that message: $c" "(it may be aimed at another repository, " "$(denial9 "$c")"
done
out=$(denial9 "gh pr merge 5 -R o/r")
check_contains "the denial says the gate's merge here may be the wrong one" \
  "(it may be aimed at another repository, and the gate's merge here merges only this work order's pull request)" "$out"
check_contains "it names the command for this order's pull request" "Next: if you meant this order's pull request, run $RAW9_MERGE. " "$out"
check_contains "it says what to do for another repository" \
  "If you meant another repository's, do not run that: use the gate's merge in a checkout of that repository that has its own work order, or stop and give the user this command to run in their own terminal: gh pr merge <number> --repo <owner>/<repo>." "$out"

# A mention is denied too; commands that hold no merge are not.
denied9 "only a mention" "$RAW9" 'git commit -m "docs: explain gh pr merge"'
for c in 'gh pr view 5 --json mergeable' 'gh pr list --search merge' 'gh api repos/o/r/pulls/5' 'git merge main' 'gh pr view 5 && git merge main' "cd \"$HIGH9\" && gh pr checks 5"; do
  rawmerge9 "not a merge" "$HIGH9" "allow allow 0" "$c"
done
echo '{broken' > "$RAW9/.factory/state.json"
denied9 "an unreadable order" "$RAW9" "gh pr merge 5"
check_contains "the denial on an unreadable order names the gate's merge, which names the repair" "Next: run $RAW9_MERGE, which merges only this work order's pull request. " "$(denial9)"

# An agent that does what the denial says ends with the gate's merge: that command passes every hook, though the
# gate runs a raw merge inside it, and it merges the pull request and closes the order.
order9
next9=$(claude_pre "$REPO9" "gh pr merge 5 --squash" 2>&1 | sed -n "s/.*Next: run \('.*' merge --root '[^']*'\), which merges .*/\1/p")
check "the command in the denial passes every hook" "allow allow 0" "$(HOME="$GH7/home" hooks "$REPO9" "${next9:-none}")"
out=$(HOME="$GH7/home" PATH="$GH7/bin:$PATH" bash -c "${next9:-false}" 2>&1); rc=$?
check "the command in the denial merges and closes the order" "0 closed" "$rc $([ -e "$REPO9/.factory" ] && echo open || echo closed)"
check_contains "the merge it made is the gate's" "[pr][merge][5][--squash][--match-head-commit]" "$(gh7_log)"

# The printed command names the order's own root, whatever characters its path holds.
ODD9="$T/odd \$HOME \"q\" it's \`x\` repo"
git init -q -b main "$ODD9"
git -C "$ODD9" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m init
bash "$GATE" init --root "$ODD9" --task "Odd" --mode local-only >/dev/null
next9=$(claude_pre "$ODD9" "gh pr merge 5" 2>&1 | sed -n 's/.*, then run \(.*\)\. If the command only.*/\1/p')
check_contains "the command in the denial finds an order at an odd path" "Factory: mode is local-only" "$(bash -c "${next9:-false}" 2>&1)"

# 24j. GIT_DIR and GIT_WORK_TREE cannot point a gate command at another repository than --root
got=$(GIT_DIR="$HIGH9/.git" GIT_WORK_TREE="$HIGH9" FACTORY_TEST_OFFLINE=1 bash "$GATE" status --root "$REPO9" --json | jq -r .root)
check "GIT_DIR does not override --root" "$(git -C "$REPO9" rev-parse --show-toplevel)" "$got"

echo "---"
echo "Passed: $pass  Failed: $fail"
[ "$fail" -eq 0 ]
