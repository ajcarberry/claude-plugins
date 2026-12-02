#!/bin/bash
# Behaviour tests for the validation-stamp hooks. Run: bash hooks.test.sh
# Scenario: the session's cwd is the main checkout, the mission lives in a
# worktree. Each hook must act on the tree being edited or pushed, not on cwd.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (want $2, got $3)"; fail=1; fi; }

git init -q "$T/main"
git -C "$T/main" commit -q --allow-empty -m init
git -C "$T/main" worktree add -q -b feat "$T/wt"
mkdir -p "$T/main/.claude/mission" "$T/wt/.claude/mission"
echo clean > "$T/main/.claude/mission/validation-stamp"
echo clean > "$T/wt/.claude/mission/validation-stamp"

edit() { jq -n --arg cwd "$1" --arg f "$2" '{cwd:$cwd,tool_input:{file_path:$f}}' | bash "$HERE/stamp-dirty.sh"; }
gate() { jq -n --arg cwd "$1" --arg c "$2" '{cwd:$cwd,tool_input:{command:$c}}' | LAUNCHPAD_SKIP_GATE= bash "$HERE/merge-gate.sh" 2>/dev/null; echo $?; }

# stamp-dirty: an edit in the worktree dirties the worktree's stamp only.
edit "$T/main" "$T/wt/file.txt"
check "edit in worktree dirties worktree stamp" dirty "$(cat "$T/wt/.claude/mission/validation-stamp")"
check "edit in worktree leaves cwd stamp alone" clean "$(cat "$T/main/.claude/mission/validation-stamp")"

# merge-gate: a push aimed at the worktree reads the worktree's stamp.
echo clean > "$T/wt/.claude/mission/validation-stamp"
echo dirty > "$T/main/.claude/mission/validation-stamp"
check "cd <worktree> && git push uses worktree stamp (clean)" 0 "$(gate "$T/main" "cd $T/wt && git push -u origin feat")"
check "git -C <worktree> push uses worktree stamp (clean)" 0 "$(gate "$T/main" "git -C $T/wt push")"
echo dirty > "$T/wt/.claude/mission/validation-stamp"
echo clean > "$T/main/.claude/mission/validation-stamp"
check "cd <worktree> && git push blocks on dirty worktree stamp" 2 "$(gate "$T/main" "cd $T/wt && git push")"
check "git -C <worktree> push blocks on dirty worktree stamp" 2 "$(gate "$T/main" "git -C $T/wt push")"

# Unchanged behaviour: no target named → cwd's mission decides.
echo dirty > "$T/main/.claude/mission/validation-stamp"
check "bare git push uses cwd stamp (dirty blocks)" 2 "$(gate "$T/main" "git push")"
check "non-push command passes" 0 "$(gate "$T/main" "git status")"
edit "$T/main" "$T/main/.claude/mission/log.md"
check "mission-state edit does not dirty" dirty "$(cat "$T/main/.claude/mission/validation-stamp")"

# A `~` target is the user's home, as the shell reads it, not a cwd subdir.
mkdir -p "$T/home"
git init -q "$T/home/other"
check "cd ~/<repo without mission> && git push passes despite dirty cwd stamp" 0 "$(HOME="$T/home" gate "$T/main" "cd ~/other && git push")"
check "git -C ~/<repo without mission> push passes despite dirty cwd stamp" 0 "$(HOME="$T/home" gate "$T/main" "git -C ~/other push")"
mkdir -p "$T/home/other/.claude/mission" && echo dirty > "$T/home/other/.claude/mission/validation-stamp"
echo clean > "$T/main/.claude/mission/validation-stamp"
check "cd ~/<repo> && git push blocks on that repo's dirty stamp" 2 "$(HOME="$T/home" gate "$T/main" "cd ~/other && git push")"

exit $fail
