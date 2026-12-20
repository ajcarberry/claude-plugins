#!/bin/bash
# Thin Antigravity hook adapter for PreToolUse (run_command) and SessionStart.
# Emits strict camelCase protojson and ALWAYS exits 0 (non-zero fails open in AGY).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
GATE="$HERE/factory-gate.sh"

INPUT=$(cat)
EVENT=$(printf '%s' "$INPUT" | jq -r '.hookEventName // "PreToolUse"')
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // .workspacePaths[0] // empty')
[ -n "$CWD" ] || CWD="$PWD"

if [ "$EVENT" = "SessionStart" ]; then
  USER_INPUT=$(printf '%s' "$INPUT" | jq -r '.lastUserInput // empty')
  CTX=$("$GATE" session-start --cwd "$CWD" --user-input "$USER_INPUT" || true)
  if [ -n "$CTX" ]; then
    jq -n --arg c "$CTX" '{injectSteps:[{systemMessage:{systemMessage:$c}}]}'
  else
    printf '{}\n'
  fi
  exit 0
fi

CMD=$(printf '%s' "$INPUT" | jq -r '.toolCall.args.CommandLine // empty')
if [ -z "$CMD" ]; then
  jq -n '{decision:"allow"}'
  exit 0
fi

RES=$("$GATE" check-cmd --cwd "$CWD" --cmd "$CMD" --harness agy)
DECISION=$(printf '%s' "$RES" | jq -r '.decision')
REASON=$(printf '%s' "$RES" | jq -r '.reason')

case "$DECISION" in
  allow)
    jq -n '{decision:"allow"}'
    ;;
  ask)
    jq -n --arg r "$REASON" '{decision:"force_ask",reason:$r}'
    ;;
  deny)
    jq -n --arg r "$REASON" '{decision:"deny",reason:$r}'
    ;;
  *)
    jq -n '{decision:"allow"}'
    ;;
esac
exit 0
