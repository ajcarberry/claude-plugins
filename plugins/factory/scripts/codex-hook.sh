#!/bin/bash
# Thin Codex hook adapter for PreToolUse (Bash) and SessionStart.
# Note: Codex does not support "ask" on PreToolUse, so "ask" maps to deny (exit 2).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
GATE="$HERE/factory-gate.sh"

INPUT=$(cat)
EVENT=$(printf '%s' "$INPUT" | jq -r '.hook_event_name // "PreToolUse"')
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
[ -n "$CWD" ] || CWD="$PWD"

if [ "$EVENT" = "SessionStart" ]; then
  USER_INPUT=$(printf '%s' "$INPUT" | jq -r '.prompt // .last_user_input // empty')
  CTX=$("$GATE" session-start --cwd "$CWD" --user-input "$USER_INPUT" || true)
  if [ -n "$CTX" ]; then
    jq -n --arg c "$CTX" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$c}}'
  fi
  exit 0
fi

CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty')
[ -n "$CMD" ] || exit 0

RES=$("$GATE" check-cmd --cwd "$CWD" --cmd "$CMD" --harness codex)
DECISION=$(printf '%s' "$RES" | jq -r '.decision')
REASON=$(printf '%s' "$RES" | jq -r '.reason')

case "$DECISION" in
  allow)
    exit 0
    ;;
  ask|deny)
    printf '%s\n' "$REASON" >&2
    exit 2
    ;;
esac
exit 0
