#!/bin/bash
# factory-gate.sh — Deterministic traveler state machine, content-addressed
# tree-hash validation stamp, and Poka-Yoke push/PR/merge gate for the factory plugin.
set -euo pipefail
# --root names the repository. These would silently override it in every git call.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR

usage() {
  echo "Usage: factory-gate.sh <init|set-stakes|advance|next|status|validate|stamp-fail|brief|record-review|rethink|push|pr|merge|repin-inspect|check-cmd|session-start|archive|clean> [options]" >&2
  exit 2
}

[ $# -ge 1 ] || usage
SUBCMD="$1"
shift
GATE_SELF="$(cd "$(dirname "$0")" && pwd -P)/$(basename "$0")"

# One-line refusal: what is wrong (why), then the command or action that fixes it.
refuse() {
  echo "Factory: $1. Next: $2." >&2
  exit 1
}

# Quotes one argument for a command printed in a Next: line.
shell_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

require_jq() {
  command -v jq >/dev/null 2>&1 || { echo "factory-gate: jq is required" >&2; exit 1; }
}

stakes_rank() {
  case "$1" in
    low) echo 1 ;;
    standard) echo 2 ;;
    high) echo 3 ;;
    *) echo 0 ;;
  esac
}

iso_now() {
  date -u +"%Y-%m-%dT%H:%M:%SZ"
}

resolve_root() {
  local dir="$1"
  git -C "$dir" rev-parse --show-toplevel 2>/dev/null || echo "$dir"
}

current_branch_of() {
  local root="$1"
  local b
  b=$(git -C "$root" branch --show-current 2>/dev/null || true)
  if [ -n "$b" ]; then
    printf '%s' "$b"
  else
    printf 'DETACHED'
  fi
}

ensure_exclude() {
  local root="$1"
  local common_dir exclude_file
  common_dir=$(git -C "$root" rev-parse --git-common-dir 2>/dev/null) || return 0
  case "$common_dir" in
    /*) ;;
    *) common_dir="$root/$common_dir" ;;
  esac
  exclude_file="$common_dir/info/exclude"
  mkdir -p "$(dirname "$exclude_file")"
  touch "$exclude_file"
  grep -qx '\.factory/' "$exclude_file" 2>/dev/null || printf '.factory/\n' >> "$exclude_file"
}

migrate_legacy() {
  local root="$1"
  if [ ! -d "$root/.factory" ] && [ -d "$root/.claude/mission" ]; then
    mv "$root/.claude/mission" "$root/.factory"
  fi
}

load_config_json() {
  local root="$1"
  local defaults='{"auto_ship":true,"auto_ship_max_stakes":"standard","multi_provider":false,"providers":["claude","codex","antigravity"],"allowed_repos":[]}'
  local global_cfg="$HOME/.agents/factory.json"
  local repo_cfg="$root/.agents/factory.json"
  local merged="$defaults"
  if [ -f "$global_cfg" ]; then
    merged=$(jq -s '.[0] * .[1]' <(printf '%s' "$merged") "$global_cfg" 2>/dev/null || printf '%s' "$merged")
  fi
  if [ -f "$repo_cfg" ]; then
    merged=$(jq -s '.[0] * .[1]' <(printf '%s' "$merged") "$repo_cfg" 2>/dev/null || printf '%s' "$merged")
  fi
  printf '%s' "$merged"
}

# Prints the first config file that exists but holds no JSON object, or nothing. load_config_json skips
# such a file, so whoever decides by auto_ship must ask here first: it may have said false.
unreadable_config() {
  local f
  for f in "$HOME/.agents/factory.json" "$1/.agents/factory.json"; do
    if [ -e "$f" ] && [ "$(jq -r 'type' "$f" 2>/dev/null)" != "object" ]; then
      printf '%s' "$f"
      return 0
    fi
  done
}

route_for_tier_and_mode() {
  local tier="$1" mode="${2:-full}"
  local base_route
  case "$tier" in
    1|2) base_route='["order","test-first","build","validate","inspect","pack","ship"]' ;;
    3|4) base_route='["order","spike","decision","blueprint","redline","test-first","build","validate","inspect","pack","ship"]' ;;
    *) base_route='["order","test-first","build","validate","inspect","pack","ship"]' ;;
  esac
  case "$mode" in
    plan-only)
      case "$tier" in
        1|2) echo '["order"]' ;;
        *) echo '["order","spike","decision","blueprint","redline"]' ;;
      esac
      ;;
    local-only)
      printf '%s' "$base_route" | jq -c 'map(select(. != "pack" and . != "ship"))'
      ;;
    no-auto-ship)
      printf '%s' "$base_route" | jq -c 'map(select(. != "ship"))'
      ;;
    *)
      printf '%s\n' "$base_route"
      ;;
  esac
}

default_branch_for() {
  local root="$1"
  local ref
  ref=$(git -C "$root" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)
  if [ -n "$ref" ]; then
    echo "${ref#origin/}"
    return 0
  fi
  if git -C "$root" show-ref --verify --quiet refs/heads/main; then
    echo "main"
  elif git -C "$root" show-ref --verify --quiet refs/heads/master; then
    echo "master"
  else
    echo "main"
  fi
}

check_stamp_fresh() {
  local root="$1"
  local stamp_file="$root/.factory/validation-stamp"
  [ -f "$stamp_file" ] || return 1
  local dirty
  dirty=$(git -C "$root" status --porcelain 2>/dev/null || echo "err")
  [ -z "$dirty" ] || return 1
  local cur_tree cur_head cur_branch
  cur_tree=$(git -C "$root" rev-parse 'HEAD^{tree}' 2>/dev/null) || return 1
  cur_head=$(git -C "$root" rev-parse HEAD 2>/dev/null) || return 1
  cur_branch=$(current_branch_of "$root")
  local line status s_tree s_head s_branch _ts
  line=$(head -n 1 "$stamp_file")
  read -r status s_tree s_head s_branch _ts <<< "$line"
  [ "$status" = "clean" ] && [ "$s_tree" = "$cur_tree" ] && [ "$s_head" = "$cur_head" ] && [ "$s_branch" = "$cur_branch" ]
}

can_auto_ship() {
  local stakes="$1" cfg_json="$2"
  local auto_ship max_stakes s_rank m_rank
  auto_ship=$(printf '%s' "$cfg_json" | jq -r 'if has("auto_ship") then (.auto_ship | tostring) else "true" end')
  [ "$auto_ship" = "true" ] || return 1
  # High stakes NEVER auto-ships
  [ "$stakes" != "high" ] || return 1
  max_stakes=$(printf '%s' "$cfg_json" | jq -r 'if has("auto_ship_max_stakes") and (.auto_ship_max_stakes | type) == "string" then .auto_ship_max_stakes else "standard" end')
  s_rank=$(stakes_rank "$stakes")
  m_rank=$(stakes_rank "$max_stakes")
  [ "$s_rank" -gt 0 ] && [ "$m_rank" -gt 0 ] && [ "$s_rank" -le "$m_rank" ]
}

# An order that cannot be read, or names no branch or base, must not pass as one that says nothing.
require_readable_state() {
  [ "$(jq -r '[.branch, .base] | all(type == "string" and . != "")' "$1" 2>/dev/null)" = "true" ] || \
    refuse "$1 is unreadable or names no branch and base (it holds the work order)" \
      "ask the user to repair or remove that file"
}

cmd_init() {
  require_jq
  local root_arg="$PWD" task="" stakes="standard" tier="2" base="" mode="full"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --task) task="$2"; shift 2 ;;
      --stakes) stakes="$2"; shift 2 ;;
      --tier) tier="$2"; shift 2 ;;
      --base) base="$2"; shift 2 ;;
      --mode) mode="$2"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local rank
  rank=$(stakes_rank "$stakes")
  [ "$rank" -gt 0 ] || { echo "Invalid stakes: $stakes" >&2; exit 2; }

  local root
  root=$(resolve_root "$root_arg")
  migrate_legacy "$root"
  if [ -f "$root/.factory/state.json" ]; then
    require_readable_state "$root/.factory/state.json"
    refuse "$root already has a work order, at step $(jq -r '"\(.current_step) on \(.branch)"' "$root/.factory/state.json") (init would replace it)" \
      "finish it, or run \"$GATE_SELF\" archive --root \"$root\" && \"$GATE_SELF\" clean --root \"$root\" to close it, then run init again"
  fi
  ensure_exclude "$root"
  mkdir -p "$root/.factory"

  local branch now route order_id
  branch=$(current_branch_of "$root")
  [ -n "$base" ] || base=$(default_branch_for "$root")
  now=$(iso_now)
  order_id="$(date -u +%Y%m%dT%H%M%SZ)-$$"

  local state_file="$root/.factory/state.json"
  if [ "$stakes" = "high" ] && [ "$tier" -lt 4 ]; then
    tier="4"
  fi
  route=$(route_for_tier_and_mode "$tier" "$mode")
  # An adopted branch is on origin already: only what lands there later can be a push that skipped the gate.
  local origin_at_start
  origin_at_start=$(git -C "$root" rev-parse --verify -q "refs/remotes/origin/$branch") || origin_at_start=""

  local tmp="$state_file.tmp.$$"
  jq -n \
    --arg id "$order_id" \
    --arg task "$task" \
    --arg stakes "$stakes" \
    --arg branch "$branch" \
    --arg base "$base" \
    --arg mode "$mode" \
    --arg now "$now" \
    --arg origin_at_start "$origin_at_start" \
    --argjson tier "$tier" \
    --argjson route "$route" \
    '{
      version: 2,
      id: $id,
      task: $task,
      mode: $mode,
      tier: $tier,
      stakes: $stakes,
      stakes_floor: $stakes,
      branch: $branch,
      base: $base,
      route: $route,
      current_step: "order",
      completed_steps: [],
      review_cycles: 0,
      ci_cycles: 0,
      push_count: 0,
      max_review_cycles: 2,
      max_ci_cycles: 2,
      max_pushes: 6,
      reviews: [],
      origin_at_start: $origin_at_start,
      created_at: $now,
      updated_at: $now
    }' > "$tmp"
  mv "$tmp" "$state_file"
  touch "$root/.factory/log.md"
  cat "$state_file"
}

cmd_set_stakes() {
  require_jq
  local root_arg="$PWD" stakes=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --stakes) stakes="$2"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local new_rank
  new_rank=$(stakes_rank "$stakes")
  [ "$new_rank" -gt 0 ] || { echo "Invalid stakes: $stakes" >&2; exit 2; }
  local root state_file cur_floor cur_rank cur_tier cur_mode new_tier new_route now
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || { echo "No active work order at $state_file" >&2; exit 1; }
  cur_floor=$(jq -r '.stakes_floor // .stakes // "low"' "$state_file")
  cur_rank=$(stakes_rank "$cur_floor")
  if [ "$new_rank" -lt "$cur_rank" ]; then
    echo "Cannot downgrade stakes floor from $cur_floor to $stakes" >&2
    exit 1
  fi
  cur_tier=$(jq -r '.tier // 2' "$state_file")
  cur_mode=$(jq -r '.mode // "full"' "$state_file")
  new_tier="$cur_tier"
  if [ "$stakes" = "high" ] && [ "$new_tier" -lt 4 ]; then
    new_tier="4"
  fi
  new_route=$(route_for_tier_and_mode "$new_tier" "$cur_mode")
  now=$(iso_now)
  local tmp="$state_file.tmp.$$"
  jq --arg s "$stakes" --arg now "$now" --argjson tier "$new_tier" --argjson route "$new_route" \
    '.stakes = $s | .stakes_floor = $s | .tier = $tier | .route = $route | .updated_at = $now' \
    "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
  cat "$state_file"
}

cmd_advance() {
  require_jq
  local root_arg="$PWD" step="" bump=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --step) step="$2"; shift 2 ;;
      --bump) bump="$2"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local root state_file now
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || { echo "No active work order" >&2; exit 1; }
  if [ "$bump" = "review_cycles" ]; then
    echo "Note: review cycles are counted from record-review, so --bump review_cycles was ignored. Next: nothing to do; the gate counted this pass when it was recorded." >&2
    bump=""
  fi
  local used max
  case "$bump" in
    ci_cycles)
      used=$(jq -r '.ci_cycles // 0' "$state_file"); max=$(jq -r '.max_ci_cycles // 2' "$state_file")
      [ "$used" -lt "$max" ] || refuse "the CI fix budget is used up ($used of $max cycles)" \
        "stop and escalate to the user with the failing CI check (Andon Cord)" ;;
    flake_reruns)
      used=$(jq -r '.flake_reruns // 0' "$state_file"); max=2
      [ "$used" -lt "$max" ] || refuse "the flake re-run budget is used up ($used of $max re-runs)" \
        "stop and escalate to the user with the failing check and the evidence that it is a flake (Andon Cord)" ;;
  esac
  now=$(iso_now)
  local tmp="$state_file.tmp.$$"
  jq --arg step "$step" --arg bump "$bump" --arg now "$now" '
    (if $step != "" and $step != .current_step then
      .completed_steps = ((.completed_steps + [.current_step]) | unique) |
      .current_step = $step
    else . end) |
    (if $bump == "ci_cycles" then .ci_cycles += 1
     elif $bump == "push_count" then .push_count += 1
     elif $bump == "flake_reruns" then .flake_reruns = ((.flake_reruns // 0) + 1)
     else . end) |
    .updated_at = $now
  ' "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
  cat "$state_file"
}

# Prints one line for each publishing step of the order that was done without the gate. Notes, never
# refusals: raw git and gh commands are not policed. Reads local state only, so it is fit for a hook.
skipped_gate_notes() {
  local root="$1" state_file="$2" branch mode tip expected pr push_next pr_next
  branch=$(jq -r '.branch // ""' "$state_file")
  mode=$(jq -r '.mode // "full"' "$state_file")
  push_next="run \"$GATE_SELF\" push --root \"$root\""
  pr_next="write the body to a file, then run \"$GATE_SELF\" pr --root \"$root\" --body-file '<file>'"
  case "$mode" in
    local-only|plan-only) push_next="tell the user; mode is $mode, which asked for nothing to be published"; pr_next="$push_next" ;;
  esac
  # The base branch moves on origin without any push of ours. Orders without origin_at_start predate it.
  tip=$(git -C "$root" rev-parse --verify -q "refs/remotes/origin/$branch") || tip=""
  expected=$(jq -r '.last_pushed // .origin_at_start // "unknown"' "$state_file")
  if [ -n "$tip" ] && [ "$expected" != "unknown" ] && [ "$tip" != "$expected" ] && [ "$branch" != "$(jq -r '.base // ""' "$state_file")" ]; then
    echo "Note: origin/$branch is at ${tip:0:12}, which the gate did not push (its checks and the push count did not apply). Next: $push_next."
  fi
  pr=$(jq -r '.unrecorded_pr // ""' "$state_file")
  [ -z "$pr" ] || echo "Note: PR $pr was not opened or updated by the gate (its body and draft rules did not apply). Next: $pr_next."
}

# Prints what the gate would refuse at the publishing step that is under way or comes next ($3), or nothing.
publish_blockers() {
  local root="$1" state_file="$2" step="$3" out used max
  case "$step" in
    pack) step=push ;;
    ship) step=merge ;;
    *) return 0 ;;
  esac
  out=$(require_publishable "$root" "$state_file" "$step" "\"$GATE_SELF\" $step --root \"$root\"" 2>&1) || printf '%s\n' "$out"
  used=$(jq -r '.push_count // 0' "$state_file")
  max=$(jq -r '.max_pushes // 6' "$state_file")
  if [ "$step" = "push" ] && [ "$used" -ge "$max" ] \
    && [ "$(jq -r '.last_pushed // ""' "$state_file")" != "$(git -C "$root" rev-parse HEAD 2>/dev/null)" ]; then
    echo "Factory: the push budget is used up ($used of $max pushes). Next: stop and escalate to the user (Andon Cord)."
  fi
}

cmd_next() {
  require_jq
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root state_file
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  if [ ! -f "$state_file" ]; then
    jq -n '{has_work_order:false,current_step:null,next_step:"order",procedure:"procedures/01-order.md",blocked_by:[],notes:[]}'
    exit 0
  fi
  local notes step blockers
  notes=$(skipped_gate_notes "$root" "$state_file")
  # The publishing step under way, or else the one that comes next.
  step=$(jq -r '.current_step as $c | if $c == "pack" or $c == "ship" then $c else .route as $r | ($r | index($c)) as $i | if $i == null then "" else ($r[$i + 1] // "") end end' "$state_file")
  blockers=$(publish_blockers "$root" "$state_file" "$step")
  jq --arg notes "$notes" --arg blockers "$blockers" '
    def lines: split("\n") | map(select(. != ""));
    .current_step as $cur |
    .route as $r |
    ($r | index($cur)) as $idx |
    (if $cur == "done" then "done"
     elif $idx != null and ($idx + 1) < ($r | length) then $r[$idx + 1]
     elif $idx != null then "done"
     else ($r[0] // "done") end) as $nxt |
    {
      has_work_order: true,
      mode: (.mode // "full"),
      current_step: $cur,
      next_step: $nxt,
      tier: .tier,
      stakes: .stakes,
      # Budgets count cycles/pushes already used; trip only once one beyond the budget was needed.
      budgets_ok: (.review_cycles <= .max_review_cycles and .ci_cycles <= .max_ci_cycles and .push_count <= .max_pushes),
      review_cycles: .review_cycles,
      ci_cycles: .ci_cycles,
      push_count: .push_count,
      blocked_by: ($blockers | lines),
      notes: ($notes | lines)
    }
  ' "$state_file"
}

# Runs a read-only gh command in the repository at $1 and prints its output, or on failure
# gh's message. GH_REPO would point gh at another repository, so it is unset.
gh_read() {
  local root="$1" out err_file rc=0
  shift
  command -v gh >/dev/null 2>&1 || { echo "gh is not installed"; return 1; }
  err_file=$(mktemp)
  out=$(cd "$root" && unset GH_REPO && gh "$@" 2>"$err_file") || { rc=1; out=$(cat "$err_file"); }
  rm -f "$err_file"
  [ "$rc" -eq 0 ] || [ -n "$out" ] || out="gh $1 $2 failed"
  printf '%s\n' "$out"
  return "$rc"
}

# Prints pull request $2, or the current branch's when $2 is empty, as JSON, or null when there is none. Only gh's own
# "no pull requests found" (or a repository with no remote) means none: any other failure
# prints its reason instead and returns 1.
lookup_branch_pr() {
  local root="$1" out
  if [ -z "$(git -C "$root" remote 2>/dev/null)" ]; then echo null; return 0; fi
  if out=$(gh_read "$root" pr view ${2:+"$2"} --json number,url,state,isDraft,author,baseRefName,headRefName,headRefOid,mergeable); then
    [ "$(printf '%s' "$out" | jq -r 'type == "object" and (.number | type == "number" and . > 0 and floor == .) and (.author | type) == "object"' 2>/dev/null)" = "true" ] || \
      { echo "gh pr view printed no pull request with a number and an author"; return 1; }
    printf '%s\n' "$out"
    return 0
  fi
  case "$out" in
    *"no pull requests found"*) echo null ;;
    *) printf '%s\n' "$out"; return 1 ;;
  esac
}

cmd_status() {
  require_jq
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --json) shift ;;
      *) shift ;;
    esac
  done
  local root branch def_branch dirty head_sha tree_sha state_file has_order="false" stamp_fresh="false"
  root=$(resolve_root "$root_arg")
  branch=$(current_branch_of "$root")
  def_branch=$(default_branch_for "$root")
  dirty=$(git -C "$root" status --porcelain 2>/dev/null || true)
  head_sha=$(git -C "$root" rev-parse HEAD 2>/dev/null || echo "")
  tree_sha=$(git -C "$root" rev-parse 'HEAD^{tree}' 2>/dev/null || echo "")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] && has_order="true"
  if check_stamp_fresh "$root"; then stamp_fresh="true"; fi

  # pr_error set means the lookup failed, so whose pull request this is stays unknown.
  local cfg bad_config pr_json='null' gh_user="" pr_error=""
  cfg=$(load_config_json "$root")
  bad_config=$(unreadable_config "$root")
  if [ "${FACTORY_TEST_OFFLINE:-0}" = "1" ]; then
    pr_error="lookup skipped (FACTORY_TEST_OFFLINE)"
  else
    gh_user=$(gh api user --jq '.login' 2>/dev/null) || gh_user=""
    if ! pr_json=$(lookup_branch_pr "$root"); then
      pr_error="$pr_json"
      pr_json='null'
    elif [ "$pr_json" != "null" ] && [ -z "$gh_user" ]; then
      pr_error="could not tell which GitHub user you are; run gh auth status"
    fi
  fi

  local state_json='null' stakes="standard" mode="full" auto_ship_allowed="false" notes=""
  if [ -f "$state_file" ]; then
    # Kept in the traveler, so that next and session-start can repeat the note without asking GitHub.
    if [ -z "$pr_error" ] && [ "$branch" = "$(jq -r '.branch // ""' "$state_file")" ]; then
      local raw_pr tmp="$state_file.tmp.$$"
      raw_pr=$(printf '%s' "$pr_json" | jq --arg me "$gh_user" --slurpfile st "$state_file" \
        'if . != null and .state == "OPEN" and .author.login == $me and .number != $st[0].pr_number then .number else null end')
      if [ "$raw_pr" != "$(jq '.unrecorded_pr' "$state_file")" ]; then
        jq --argjson pr "$raw_pr" '.unrecorded_pr = $pr' "$state_file" > "$tmp"
        mv "$tmp" "$state_file"
      fi
    fi
    notes=$(skipped_gate_notes "$root" "$state_file")
    state_json=$(cat "$state_file")
    stakes=$(jq -r '.stakes_floor // .stakes // "standard"' "$state_file")
    mode=$(jq -r '.mode // "full"' "$state_file")
  fi
  if [ "$mode" != "no-auto-ship" ] && [ -z "$bad_config" ] && can_auto_ship "$stakes" "$cfg"; then auto_ship_allowed="true"; fi

  jq -n \
    --arg root "$root" \
    --arg branch "$branch" \
    --arg default_branch "$def_branch" \
    --argjson dirty "$([ -n "$dirty" ] && echo true || echo false)" \
    --arg head "$head_sha" \
    --arg tree "$tree_sha" \
    --argjson has_work_order "$has_order" \
    --argjson stamp_fresh "$stamp_fresh" \
    --argjson auto_ship_allowed "$auto_ship_allowed" \
    --arg gh_user "$gh_user" \
    --argjson pr "$pr_json" \
    --arg pr_error "$pr_error" \
    --argjson state "$state_json" \
    --argjson config "$cfg" \
    --arg bad_config "$bad_config" \
    --arg notes "$notes" \
    '{
      root: $root,
      branch: $branch,
      default_branch: $default_branch,
      on_default_branch: ($branch == $default_branch),
      dirty: $dirty,
      head: $head,
      tree: $tree,
      has_work_order: $has_work_order,
      stamp_fresh: $stamp_fresh,
      auto_ship_allowed: $auto_ship_allowed,
      gh_user: $gh_user,
      pr: $pr,
      foreign_pr: (if $pr_error != "" then "unknown" elif $pr != null then ($pr.author.login != $gh_user) else false end),
      pr_lookup_error: (if $pr_error != "" then $pr_error else null end),
      pr_closed_or_merged: (if $pr != null then ($pr.state == "MERGED" or $pr.state == "CLOSED") else false end),
      state: $state,
      config: $config,
      config_error: (if $bad_config != "" then "\($bad_config) is unreadable; ask the user to repair or remove it" else null end),
      notes: ($notes | split("\n") | map(select(. != "")))
    }'
}

# True when shell command $1 is not empty and joins commands only with "&&" and "|", so that with pipefail a failed one
# fails the whole. After ";", "||", "&" or a line break it can still end in exit 0. Whether a single command reports its
# own failure is up to that command: test -z "$(grep x missing-file)" passes, here as in any shell.
exit_code_is_honest() {
  local bare
  [[ "$1" == *[![:space:]]* ]] || return 1
  bare=$(printf '%s' "$1" | tr '\n' ';' | LC_ALL=C sed -E "s/\\\\.//g; s/'[^']*'//g; s/\"[^\"]*\"//g; s/[<>]&|&>//g; s/&&//g")
  case "$bare" in *";"*|*"||"*|*"&"*) return 1 ;; esac
}

# Refuses to go on with $3 because of $2 until the questions about it are answered in writing.
refuse_until_rethought() {
  refuse "$2" "run \"$GATE_SELF\" rethink --root \"$1\" --about $(shell_quote "$3") --need '<what do we really need to know? Say it without naming the check>' --assumes '<what does this check or finding assume, and has the failure just shown that to be wrong? So is the work broken, or the check? Point to the evidence in the source or the documentation; hard to pass is no evidence>' --direct '<what is the most direct way to know it?>' --next <fix|replace|ask>. The work is broken: fix the work and leave the check alone. The check is broken: replace it with the most direct one, do not make it smarter; --with '<the new check>' and --proof '<how you saw it fail when what we care about is really broken, and pass when it is fine>'; the old one stays until the independent reviewer confirms that. Anything else, so also when it is not needed at all or you cannot repair the cause here: ask, with --recommend '<what you would do>', and go on with the rest of the work. Never remove, skip or weaken a test, a check, a requirement or a security finding on your own"
}

# Prints the current branch's rethinks as a JSON array, oldest first. For one subject only the last one counts.
rethinks_of() {
  local out
  out=$(jq -c --arg b "$(current_branch_of "$1")" '.[$b] // []' "$1/.factory/rethinks.json" 2>/dev/null) || out=""
  printf '%s' "${out:-[]}"
}

# Prints, as a JSON array, the subjects that wait for the user's answer or for the reviewer's confirmation.
waiting_subjects() {
  rethinks_of "$1" | jq -c 'group_by(.about) | map(last | select(.waits) | .about)'
}

# Adds rethink $2 (a JSON object) for the current branch, and notes it in the log.
add_rethink() {
  local file="$1/.factory/rethinks.json" list="$1/.factory/checks.json" all branch reviews about tmp
  branch=$(current_branch_of "$1")
  about=$(jq -r '.about' <<< "$2")
  all=$(jq -c 'objects' "$file" 2>/dev/null) || all=""
  [ -n "$all" ] || all='{}'
  reviews=$(jq '.reviews | length' "$1/.factory/state.json" 2>/dev/null) || reviews=0
  jq --arg b "$branch" --argjson r "$2" --argjson n "$reviews" '.[$b] += [$r + {reviews: $n}]' <<< "$all" > "$file.tmp.$$"
  mv "$file.tmp.$$" "$file"
  printf -- '- %s rethink %s: %s\n' "$(iso_now)" "$about" "$(jq -r '"\(.next)\(.text)"' <<< "$2")" >> "$1/.factory/log.md"
  # One failure stays on the count, so the next one asks again.
  if [ -f "$list" ] && [ "$(jq '.waits' <<< "$2")" = "false" ]; then
    tmp="$list.tmp.$$"
    jq --arg b "$branch" --arg a "$about" 'if (.[$b].failed[$a] // 0) >= 2 then .[$b].failed[$a] = 1 else . end' "$list" > "$tmp"
    mv "$tmp" "$list"
  fi
}

# Records the answers before a third try. The agent may try again; a removal needs the user's words (--user), and a
# replacement the reviewer (record-review --confirms). The gate cannot tell who said something: it makes it visible.
cmd_rethink() {
  require_jq
  local root_arg="$PWD" about="" need="" assumes="" direct="" next="" with="" proof="" recommend="" user="" by_user="false"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --about) about="$2"; shift 2 ;;
      --need) need="$2"; shift 2 ;;
      --assumes) assumes="$2"; shift 2 ;;
      --direct) direct="$2"; shift 2 ;;
      --next) next="$2"; shift 2 ;;
      --with) with="$2"; shift 2 ;;
      --proof) proof="$2"; shift 2 ;;
      --recommend) recommend="$2"; shift 2 ;;
      --user) user="$2"; by_user="true"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local root text waits="false" said
  root=$(resolve_root "$root_arg")
  given() { [[ "$1" == *[![:space:]]* ]]; }
  given "$about" || refuse "an answer is missing (--about names the check or the point)" "add --about '<check or point>'"
  said="\"$GATE_SELF\" rethink --root \"$root\" --about $(shell_quote "$about") --next <fix|drop> --user '<what the user said>'"
  if [ "$by_user" = "true" ]; then
    given "$user" || refuse "--user is empty (it records what the user answered, in their words)" "ask the user, then run $said"
    case "$next" in fix|drop) ;; *) refuse "--next is '$next'" "with --user it is fix (it stays) or drop (it goes)" ;; esac
    text=", the user said: $user"
  else
    [ "$next" != "drop" ] || refuse "an agent does not remove anything on its own (only the user decides that)" \
      "propose it with --next ask --recommend '<why it can go>'; when the user has answered, run $said"
    given "$need" && given "$assumes" && given "$direct" || refuse "an answer is missing (all three questions come before the next try)" \
      "give --need, --assumes and --direct, each with text"
    [ "$next" = "ask" ] || [ "$(rethinks_of "$root" | jq --arg a "$about" 'map(select(.about == $a)) | last | .waits == true and .next == "ask"')" = "false" ] || \
      refuse "$(shell_quote "$about") waits for the user (the agent asked, so the agent does not decide it)" "when the user has answered, run $said"
    text=". We need to know: $need; the check assumes: $assumes; most direct: $direct"
    case "$next" in
      fix) ;;
      replace)
        given "$with" && given "$proof" || refuse "a replacement needs proof (a new check can pass because it checks nothing)" \
          "add --with '<the new check>' and --proof '<how you saw it fail when what we care about is really broken, and pass when it is fine>'"
        [ "$(jq --arg b "$(current_branch_of "$root")" --arg a "$about" '.[$b].checks // [] | index([$a]) != null' "$root/.factory/checks.json" 2>/dev/null)" != "true" ] \
          || exit_code_is_honest "$with" || refuse "the check $(shell_quote "$with") joins commands with ;, ||, & or a line break (a failed part could still exit 0)" "put it in a script that exits non-zero on any failure"
        waits="true"; text=", waits for an answer. New: $with; proof: $proof$text" ;;
      ask)
        given "$recommend" || refuse "a question to the user needs a recommendation" "add --recommend '<what you would do, and why>'"
        waits="true"; text=", waits for an answer$text; recommended: $recommend" ;;
      *) refuse "--next is '$next'" "use fix (try again), replace (a better check, with proof) or ask (the user decides)" ;;
    esac
  fi
  ensure_exclude "$root"
  mkdir -p "$root/.factory"
  add_rethink "$root" "$(jq -nc --arg a "$about" --arg n "$next" --arg w "$with" --arg t "$text" --argjson waits "$waits" \
    '{about: $a, next: $n, with: $w, text: ($t | gsub("\\s+"; " ")), waits: $waits, may_drop: ($n == "drop")}')"
  case "$next" in
    ask) echo "rethink: noted. Next: go on with the rest of the work, bring the user this one question with your recommendation, then run $said." ;;
    replace) echo "rethink: noted. Next: keep the old check, go on, and have the independent reviewer confirm the new one (record-review --confirms $(shell_quote "$about"))." ;;
    *) echo "rethink: noted in $root/.factory/log.md. Next: $next it." ;;
  esac
}

# Refuses another $2 review while a point of the latest one was blocked before and has no answers yet.
require_rethought_points() {
  local point
  [ -f "$1/.factory/state.json" ] || return 0
  point=$(jq -r --arg t "$2" --argjson rethinks "$(rethinks_of "$1")" '
    [.reviews | to_entries[] | select(.value.target == $t)] as $r
    | ($r | last // empty) as $last
    | first(($last.value.points // [])[] as $p
        | select([$r[] | select((.value.points // []) | index([$p]))] | length >= 2)
        | select($rethinks | map(select(.about == $p)) | last | . == null or ((.waits or .reviews > $last.key) | not))
        | $p)' "$1/.factory/state.json")
  [ -z "$point" ] || refuse_until_rethought "$1" "$2 reviews have blocked on $(shell_quote "$point") more than once (three questions come before a third try)" "$point"
}

# Prints the test files that lose lines between commit $2 and HEAD, one per line. A moved or binary file counts too.
shrunk_tests() {
  git -C "$1" -c core.quotepath=off diff --numstat --no-renames "$2" HEAD 2>/dev/null \
    | awk -F '\t' '$2 != "0" { print $3 }' | grep -iE '(^|/)(tests?|specs?|__tests__|evals?)/|(^|/)test_|[._-](test|spec)s?\.' || true
}

# Runs the checks itself and writes the clean stamp only when every one of them exits 0 on an unchanged tree. The checks
# are remembered for the branch, so a later call runs all of them again: none is left out by mistake.
cmd_validate() {
  require_jq
  local root_arg="$PWD" add='[]' drop='[]' parallel="false" bad="" unknown_arg=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --check)
        exit_code_is_honest "$2" || bad=$(shell_quote "$2")
        add=$(jq -c --arg c "$2" '. + [$c]' <<< "$add"); shift 2 ;;
      --drop) drop=$(jq -c --arg c "$2" '. + [$c]' <<< "$drop"); shift 2 ;;
      --parallel) parallel="true"; shift ;;
      *) unknown_arg="${unknown_arg:-$1}"; shift ;;
    esac
  done
  local root dir again branch snapshot list all checks unknown
  root=$(resolve_root "$root_arg")
  dir="$root/.factory"
  again="\"$GATE_SELF\" validate --root \"$root\""
  ensure_exclude "$root"
  mkdir -p "$dir"
  # Retired first, so that nothing below can leave an older green stamp behind.
  rm -f "$dir/validation-stamp"
  [ -z "$unknown_arg" ] || refuse "unknown argument $(shell_quote "$unknown_arg")" "run $again --check '<command>', with the whole command in one pair of quotes"
  [ -z "$bad" ] || refuse "the check $bad is empty or joins commands with ;, ||, & or a line break (a failed part could still exit 0)" \
    "give each command its own --check (--parallel runs them at the same time), join them with &&, or put them in a script that exits non-zero on any failure"
  [ -z "$(git -C "$root" status --porcelain 2>/dev/null || echo err)" ] || \
    refuse "the working tree is not clean (the stamp is for a commit)" "commit or discard the changes, then run $again"
  branch=$(current_branch_of "$root")
  snapshot="$(git -C "$root" rev-parse 'HEAD^{tree}' HEAD | tr '\n' ' ')$branch"

  # Two runs at once would each see only their own checks, so neither may write a stamp.
  local pending="$dir/validation-pending" owner
  if ! (set -C; echo "$$ $snapshot" > "$pending") 2>/dev/null; then
    read -r owner _ < "$pending" || owner=""
    rm -f "$pending"
    if [ -n "$owner" ] && kill -0 "$owner" 2>/dev/null; then
      refuse "another validation of $root is still running (neither run can write a stamp now)" \
        "wait for it to end, then give every check to one command: $again --parallel --check '<command>' --check '<command>'"
    fi
    echo "$$ $snapshot" > "$pending"
  fi

  list="$dir/checks.json"
  # One record per branch, so that work on another branch does not make this one forget a failed check.
  all=$(jq -c 'objects' "$list" 2>/dev/null) || all=""
  [ -n "$all" ] || all='{}'
  # A check that waits for an answer does not run, and holds the stamp. One that failed twice in a row needs answers.
  local failures stuck waiting decided own
  waiting=$(waiting_subjects "$root")
  failures=$(jq -c --arg b "$branch" '.[$b].failed // {}' <<< "$all")
  stuck=$(jq -r --argjson w "$waiting" 'first(to_entries[] | select(.value >= 2) | .key | select([.] | inside($w) | not))' <<< "$failures")
  if [ -n "$stuck" ]; then
    rm -f "$pending"
    refuse_until_rethought "$root" "the check $(shell_quote "$stuck") has failed twice in a row (three questions come before a third try)" "$stuck"
  fi
  checks=$(jq -c --arg b "$branch" '.[$b].checks // []' <<< "$all")
  unknown=$(jq -r --argjson have "$checks" '. - $have | .[]' <<< "$drop")
  # A check goes only with the user's words or a confirmed replacement, which then takes its place.
  decided=$(rethinks_of "$root" | jq -c 'group_by(.about) | map(last | select(.may_drop))')
  own=$(jq -r --argjson have "$checks" --argjson d "$decided" 'first((. - (. - $have) - ($d | map(.about)))[])' <<< "$drop")
  if [ -n "$own" ]; then
    rm -f "$pending"
    refuse_until_rethought "$root" "an agent does not remove a check on its own, and nobody has decided that $(shell_quote "$own") goes" "$own"
  fi
  add=$(jq -c --argjson d "$decided" --argjson drop "$drop" '. + ($d | map(select(.next == "replace" and ([.about] | inside($drop))) | .with))' <<< "$add")
  checks=$(jq -c --argjson add "$add" --argjson drop "$drop" 'reduce (. - $drop + $add)[] as $c ([]; if index([$c]) then . else . + [$c] end)' <<< "$checks")
  all=$(jq -c --arg b "$branch" --argjson c "$checks" '.[$b].checks = $c' <<< "$all")
  printf '%s\n' "$all" > "$list"
  if [ -n "$unknown" ] || [ "$checks" = "[]" ]; then
    rm -f "$pending"
    [ -z "$unknown" ] || refuse "there is no check $(shell_quote "$unknown") to drop (the checks are listed in $list)" "copy its exact text from there"
    refuse "no check was given (validation needs at least one command that can fail)" "run $again --check '<command>'"
  fi

  local count i cmd rc failed="" pids=""
  waiting=$(jq -c --argjson w "$waiting" '. - (. - $w)' <<< "$checks")
  checks=$(jq -c --argjson w "$waiting" '. - $w' <<< "$checks")
  count=$(jq 'length' <<< "$checks")
  rm -rf "$dir/validation-logs"
  mkdir "$dir/validation-logs"
  run_check() {
    (cd "$root" && exec bash -o pipefail -c "$(jq -r ".[$1]" <<< "$checks")") > "$dir/validation-logs/$1.log" 2>&1 < /dev/null
  }
  if [ "$parallel" = "true" ]; then
    for ((i = 0; i < count; i++)); do run_check "$i" & pids="$pids $!"; done
  fi
  # shellcheck disable=SC2086 # one word per process
  set -- $pids
  for ((i = 0; i < count; i++)); do
    rc=0
    if [ "$parallel" = "true" ]; then wait "$1" || rc=$?; shift; else run_check "$i" || rc=$?; fi
    cmd=$(jq -r ".[$i]" <<< "$checks")
    echo "== $cmd"
    tail -n 40 "$dir/validation-logs/$i.log"
    echo "== exit $rc (full output: $dir/validation-logs/$i.log)"
    if [ "$rc" -eq 0 ]; then
      failures=$(jq -c --arg c "$cmd" 'del(.[$c])' <<< "$failures")
    else
      failed="$failed${failed:+, }$(shell_quote "$cmd")"
      failures=$(jq -c --arg c "$cmd" '.[$c] = (.[$c] // 0) + 1' <<< "$failures")
    fi
  done

  local started
  started=$(cat "$pending" 2>/dev/null) || started=""
  [ "$started" = "$$ $snapshot" ] || refuse "another validation of $root started during this one (neither run can write a stamp)" "run $again, which runs all $count checks again"
  rm -f "$pending"
  jq --arg b "$branch" --argjson f "$failures" '.[$b].failed = $f' <<< "$all" > "$list"
  [ -z "$failed" ] || refuse "no stamp was written, because these checks failed: $failed" \
    "find out why (procedures/08-validate.md, Step 4), then run $again, which runs all $count checks again. A check you think is wrong stays; rethink says how to propose another"
  [ "$waiting" = "[]" ] || refuse "no stamp was written: the other checks passed, but one waits for an answer: $(jq -r 'map("\u0027\(.)\u0027") | join(", ")' <<< "$waiting")" \
    "go on with the rest of the work, and record the answer with rethink --user, or the reviewer's confirmation with record-review --confirms"
  if [ -n "$(git -C "$root" status --porcelain 2>/dev/null || echo err)" ] \
    || [ "$snapshot" != "$(git -C "$root" rev-parse 'HEAD^{tree}' HEAD | tr '\n' ' ')$(current_branch_of "$root")" ]; then
    refuse "the tree, HEAD or branch changed during validation (the checks may have seen something else)" "commit or discard the changes, then run $again"
  fi
  printf 'clean %s %s\n' "$snapshot" "$(iso_now)" > "$dir/validation-stamp.tmp.$$"
  mv "$dir/validation-stamp.tmp.$$" "$dir/validation-stamp"
  echo "validate: all $count checks passed; clean stamp written for $snapshot."
}

cmd_stamp_fail() {
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root
  root=$(resolve_root "$root_arg")
  rm -f "$root/.factory/validation-stamp" "$root/.factory/validation-pending"
}

brief_file_for() {
  case "$1" in
    impl) echo "inspect-prompt.md" ;;
    blueprint) echo "redline-prompt.md" ;;
    *) echo "" ;;
  esac
}

BRIEF_MARKER='## Task context (yours: brief keeps everything below this line when it re-pins)'

cmd_brief() {
  local root_arg="$PWD" target="" out=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --target) target="$2"; shift 2 ;;
      --out) out="$2"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local root file again
  root=$(cd "$(resolve_root "$root_arg")" && pwd -P)
  [ -n "$(brief_file_for "$target")" ] || \
    refuse "unknown brief target '$target' (a brief is for an implementation or a blueprint review)" \
      "re-run with --target impl or --target blueprint"
  again="\"$GATE_SELF\" brief --root \"$root\" --target $target"
  if [ -n "$out" ]; then
    local out_dir
    out_dir=$(cd "$(dirname "$out")" 2>/dev/null && pwd -P) || \
      refuse "the --out directory $(dirname "$out") does not exist (brief writes one file and creates no directories)" \
        "create that directory, or pass an --out path in an existing directory outside the repository"
    file="$out_dir/$(basename "$out")"
    case "$file" in
      "$root"/*) refuse "--out $file is inside the repository (the brief would dirty the tree)" \
        "pass an --out path outside $root, such as a scratch or temp directory" ;;
    esac
    again="$again --out \"$file\""
  elif [ -f "$root/.factory/state.json" ]; then
    file="$root/.factory/$(brief_file_for "$target")"
  else
    refuse "no active work order in $root (brief writes into .factory/ only inside one)" \
      "re-run with --out <file outside the repository> for a standalone review"
  fi
  if [ -n "$(git -C "$root" status --porcelain 2>/dev/null || echo err)" ]; then
    refuse "the working tree has uncommitted changes (a brief pins a commit)" \
      "commit or discard the changes, then run $again"
  fi

  require_rethought_points "$root" "$target"

  local head base merge_base context="" subject="change" points=""
  [ "$target" = "impl" ] || subject="plan"
  [ ! -f "$root/.factory/state.json" ] || points=$(jq -r --arg t "$target" --argjson rethinks "$(rethinks_of "$root")" '
    ([.reviews[] | select(.target == $t) | (.points // [])[]] + ($rethinks | map(.about))) | unique[] as $p
    | "  - \($p)" + ($rethinks | map(select(.about == $p)) | last | if . then " (\(.next)\(.text))" else "" end)' "$root/.factory/state.json")
  head=$(git -C "$root" rev-parse HEAD)
  base=""
  [ -f "$root/.factory/state.json" ] && base=$(jq -r '.base // ""' "$root/.factory/state.json")
  [ -n "$base" ] || base=$(default_branch_for "$root")
  # The local base branch is often behind the remote one, which would widen the review range.
  local range_note=""
  if merge_base=$(git -C "$root" merge-base "refs/remotes/origin/$base" HEAD 2>/dev/null); then
    base="origin/$base"
  elif merge_base=$(git -C "$root" merge-base "$base" HEAD 2>/dev/null); then
    range_note="origin/$base gives no merge base in this clone (missing or shallow), so the review range starts from the local $base and may be too wide"
  else
    merge_base="unknown"
    range_note="neither origin/$base nor $base gives a merge base in this clone (missing or shallow), so the review range is unknown"
  fi
  if [ -f "$file" ]; then
    if grep -qxF "$BRIEF_MARKER" "$file"; then
      context=$(awk -v m="$BRIEF_MARKER" 'found { print } $0 == m { found = 1 }' "$file")
    else
      # A hand-written brief from before this command: keep it as context, minus its pin lines.
      context=$(grep -vE '^(Pinned HEAD|Base|Merge base): ' "$file" || true)
    fi
  fi

  local tmp="$file.tmp.$$"
  {
    echo "# Read-only $target review brief (written by factory-gate brief; re-run it to re-pin)"
    echo
    echo "Read-only review worker — do not resume any work order or invoke plugin skills."
    echo "FACTORY_SUPPRESS_SESSION_START: 1"
    echo
    echo "Pinned HEAD: $head"
    echo "Base: $base"
    echo "Merge base: $merge_base"
    [ "$target" = "blueprint" ] && [ -f "$root/.factory/spec.md" ] && echo "Blueprint: .factory/spec.md"
    [ -f "$root/AGENTS.md" ] && echo "Repository rules: AGENTS.md"
    echo
    echo "## Rules"
    echo
    echo "- Review the pinned commit. Do not edit files, stage, commit, push, invoke skills or dispatch other agents."
    if [ "$target" = "impl" ]; then
      echo "- You may run read-only validation by name: the project's validate command, unit tests, linters and type checks. Do not run commands that change live state (deploy, apply, migrate, publish, push), even when they share a CLI with validation."
    else
      echo "- Read the blueprint and the code it cites. Do not run commands that change any state."
    fi
    echo "- Read the surrounding source first. Before you block, name a case that can really occur, and look for what else already prevents the failure; repairing it later does not count. If something this $subject adds is not needed, say so in a note."
    echo "- Block only on a real failure that this $subject causes or makes worse. An unmet acceptance criterion counts, and so does any security hole it opens or widens, however hard to trigger. What was there before, theory and preference are Nit: notes."
    echo "- Give the blockers as one JSON array of objects, every field filled in: point (a short name), where (file:line), failure (what goes wrong), trigger (the input or state that causes it), cause (how this $subject causes or worsens it), uncovered (what else could prevent it, and why it does not)."
    echo "- Block a test, check, requirement or security finding that was removed, skipped or weakened on the builder's word. It needs the user's words below, or a replacement that you confirm: check yourself that the old one rests on a wrong assumption or is less direct, and that the new one fails when what it is for is really broken and passes when it is fine. Then write 'confirmed: <its name>'."
    [ -z "$points" ] || printf '%s\n' "- Points blocked before or decided since. Use the same name if you block on one again; one that waits for the user is not yours to block again:" "$points"
    [ "$target" != "impl" ] || [ -z "$(shrunk_tests "$root" "$merge_base")" ] || { echo "- These test files lose lines against the base. Read each diff for such a removal:"; shrunk_tests "$root" "$merge_base" | sed 's/^/  - /'; }
    echo "- Report blocking findings first, then Nit: items, then a one-word verdict: clean or blocked, with the full SHA you reviewed."
    echo
    echo "$BRIEF_MARKER"
    [ -n "$context" ] && printf '%s\n' "$context"
  } > "$tmp"
  mv "$tmp" "$file"
  echo "brief: wrote $file pinned at $head."
  if [ -n "$range_note" ] && git -C "$root" remote get-url origin >/dev/null 2>&1; then
    echo "Note: $range_note. Next: git fetch origin, then run $again." >&2
  fi
}

cmd_record_review() {
  require_jq
  local root_arg="$PWD" target="impl" provider="unknown" verdict="clean" blockers="0" inline="false" given="" findings="" points='[]' confirms="" confirmed=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --target) target="$2"; shift 2 ;;
      --provider) provider="$2"; shift 2 ;;
      --verdict) verdict="$2"; shift 2 ;;
      --blockers) blockers="$2"; shift 2 ;;
      --findings) findings="$2"; shift 2 ;;
      --confirms) confirms="$2"; shift 2 ;;
      --head) given=$(printf '%s' "$2" | tr 'A-F' 'a-f'); shift 2 ;;
      --inline) inline="true"; shift ;;
      *) shift ;;
    esac
  done
  local root state_file head tree now
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  # Standalone reviews outside an active work order exit 0 cleanly without mutating state.
  [ -f "$state_file" ] || exit 0
  if [ "$inline" = "true" ]; then
    head=$(git -C "$root" rev-parse HEAD 2>/dev/null || echo "")
  else
    local brief_name
    brief_name=$(brief_file_for "$target")
    head=""
    [ -n "$brief_name" ] && head=$(sed -n 's/^Pinned HEAD: //p' "$root/.factory/$brief_name" 2>/dev/null | head -n 1 || true)
    [ -n "$head" ] || refuse "no pinned brief for the $target review (a recorded review must name the commit it covered)" \
      "run \"$GATE_SELF\" brief --root \"$root\" --target $target before the review, or add --inline for an inline pass at the current HEAD"
    # brief may have re-pinned since the review started, so the verdict must name its own commit.
    case "$given" in
      ""|*[!0-9a-f]*|?|??|???|????|?????|??????)
        refuse "the verdict names no commit SHA (it counts only for the commit the reviewer was given)" \
          "add --head <the commit SHA the reviewer named in its verdict>, or --inline for an inline pass at the current HEAD" ;;
    esac
    case "$head" in
      "$given"*) ;;
      *) refuse "the reviewer covered ${given:0:12}, but the brief now pins ${head:0:12} (a verdict counts only for the commit the reviewer was given)" \
           "have the reviewer review $head from $root/.factory/$brief_name, then record that verdict with --head $head" ;;
    esac
  fi
  require_rethought_points "$root" "$target"
  if [ -n "$confirms" ]; then
    [ "$inline$target" = "falseimpl" ] || refuse "only an independent reviewer of the implementation confirms a replacement (an inline pass is the builder's own)" \
      "have an independent reviewer check it, or ask the user"
    confirmed=$(rethinks_of "$root" | jq -c --arg a "$confirms" --arg by "$provider at ${head:0:12}" \
      'map(select(.about == $a)) | last | select(.next == "replace" and .waits) | .waits = false | .may_drop = true | .text |= sub("^, waits for an answer"; ", confirmed by \($by)")')
    [ -n "$confirmed" ] || refuse "there is no replacement of $(shell_quote "$confirms") to confirm" "copy the exact name from the brief"
  fi
  if [ "$verdict" = "blocked" ]; then
    local gap
    gap=$(jq -r 'if type != "array" or length == 0 then "it holds no JSON array of blockers" else
      first(to_entries[] | .key as $i | .value as $v | ("point", "where", "failure", "trigger", "cause", "uncovered")
        | select(($v | type) != "object" or ($v[.] | type) != "string" or ($v[.] | test("\\S") | not))
        | "blocker \($i + 1) has no \(.)") // "" end' "$findings" 2>/dev/null) || gap="it is missing or not JSON"
    [ -z "$gap" ] || refuse "the --findings file '$findings' does not support a block: $gap (a blocker is a real failure this work causes or makes worse, and nothing else covers)" \
      "have the reviewer fill in point, where, failure, trigger, cause and uncovered for each blocker; one the reviewer cannot fill in is a note, so take it out, and record the review as clean if none is left"
    points=$(jq -c 'map(.point) | unique' "$findings")
    # A new round on a point that waits for the user settles nothing: it already holds publishing.
    local asked
    asked=$(rethinks_of "$root" | jq -r --argjson p "$points" 'group_by(.about) | map(last | select(.waits and .next == "ask") | .about | select(. as $a | $p | index([$a]))) | first // ""')
    [ -z "$asked" ] || refuse "$(shell_quote "$asked") waits for the user (it already holds publishing, so another block adds nothing)" \
      "take it out of the findings, tell the user anything new in it, and record the rest, or clean if none is left; a different failure gets its own name"
    blockers=$(jq 'length' "$findings")
  fi
  tree=$(git -C "$root" rev-parse "$head^{tree}" 2>/dev/null || echo "")
  now=$(iso_now)
  local tmp="$state_file.tmp.$$"
  # Review cycles are derived: each blocked review of a target that a later review of the
  # same target followed is one fix cycle. The budget applies per target; the stored count
  # is the largest.
  jq --arg target "$target" --arg provider "$provider" --arg verdict "$verdict" \
     --argjson blockers "$blockers" --arg head "$head" --arg tree "$tree" --arg now "$now" \
     --argjson inline "$inline" --argjson points "$points" \
    '.reviews += [{target:$target,provider:$provider,verdict:$verdict,blockers:$blockers,head:$head,tree:$tree,inline:$inline,points:$points,at:$now}]
     | .review_cycles = ([.reviews | group_by(.target)[] | (.[0:-1] | map(select(.verdict == "blocked")) | length)] | max // 0)
     | .updated_at = $now' \
    "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
  [ -z "$confirmed" ] || add_rethink "$root" "$confirmed"
  echo "record-review: recorded $verdict $target review ($blockers blockers) from $provider at ${head:0:12}."
  if [ "$verdict" = "blocked" ]; then
    local prior max
    prior=$(jq --arg t "$target" '[.reviews | map(select(.target == $t)) | .[0:-1][] | select(.verdict == "blocked")] | length' "$state_file")
    max=$(jq -r '.max_review_cycles // 2' "$state_file")
    if [ "$prior" -ge "$max" ]; then
      echo "Factory: $target review still blocked after $prior fix cycles (the budget is $max). Next: stop and escalate to the user with the open blockers (Andon Cord)." >&2
    fi
  fi
}

cmd_repin_inspect() {
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root prompt head tmp
  root=$(resolve_root "$root_arg")
  prompt="$root/.factory/inspect-prompt.md"
  # Alias for one release: a gate-written brief is re-pinned by brief itself.
  if grep -qxF "$BRIEF_MARKER" "$prompt" 2>/dev/null; then
    cmd_brief --root "$root" --target impl >/dev/null
    git -C "$root" rev-parse HEAD
    return 0
  fi
  if [ -n "$(git -C "$root" status --porcelain 2>/dev/null || echo err)" ]; then
    echo "repin-inspect: working tree is not clean — commit the fix before re-pinning." >&2
    exit 1
  fi
  if ! grep -q '^Pinned HEAD: ' "$prompt" 2>/dev/null; then
    echo "repin-inspect: no 'Pinned HEAD: <sha>' line in .factory/inspect-prompt.md." >&2
    exit 1
  fi
  head=$(git -C "$root" rev-parse HEAD)
  tmp="$prompt.tmp.$$"
  sed "s/^Pinned HEAD: .*/Pinned HEAD: $head/" "$prompt" > "$tmp"
  mv "$tmp" "$prompt"
  echo "$head"
}

# Checks shared by the commands that publish: mode, branch, stamp, and a clean review at HEAD.
# $4 is the command to run again, as shown in a Next: line.
require_publishable() {
  local root="$1" state_file="$2" cmd="$3" again="$4"
  local mode branch cur_branch version
  mode=$(jq -r '.mode // "full"' "$state_file")
  branch=$(jq -r '.branch' "$state_file")
  version=$(jq -r 'if .version == null or .version == 1 then 1 else 2 end' "$state_file")
  cur_branch=$(current_branch_of "$root")

  case "$mode" in
    full|no-auto-ship) ;;
    *)
      refuse "mode is $mode (the user asked for nothing to be published)" \
        "ask the user before publishing; if they agree, start a new order with --mode no-auto-ship" ;;
  esac
  [ "$cur_branch" = "$branch" ] || refuse "on branch $cur_branch, but the work order is for $branch ($cmd publishes the order's branch only)" \
    "git switch $branch, or start a new work order for $cur_branch"
  local waiting
  waiting=$(waiting_subjects "$root" | jq -r 'map("\u0027\(.)\u0027") | join(", ")')
  [ -z "$waiting" ] || refuse "$waiting waits for an answer ($cmd publishes nothing that is undecided)" \
    "bring the user the question with your recommendation and record the answer with rethink --user, or the reviewer's confirmation of a replacement with record-review --confirms, then run $again"
  check_stamp_fresh "$root" || refuse "the validation stamp does not match this tree ($cmd publishes validated code only)" \
    "run validation (procedures/08-validate.md), which writes a fresh stamp, then run $again"

  if [ "$version" -ge 2 ]; then
    local head last_verdict last_head prior max brief_fix
    head=$(git -C "$root" rev-parse HEAD)
    last_verdict=$(jq -r '[.reviews[]? | select(.target == "impl")] | last | .verdict // ""' "$state_file")
    last_head=$(jq -r '[.reviews[]? | select(.target == "impl")] | last | .head // ""' "$state_file")
    prior=$(jq '[.reviews[]? | select(.target == "impl")] | .[0:-1] | map(select(.verdict == "blocked")) | length' "$state_file")
    max=$(jq -r '.max_review_cycles // 2' "$state_file")
    brief_fix="run \"$GATE_SELF\" brief --root \"$root\" --target impl, review that commit, then record-review with --head <that commit> (or record-review --inline for an inline pass)"
    if [ -z "$last_verdict" ]; then
      refuse "no implementation review is recorded ($cmd publishes reviewed code only)" "$brief_fix"
    elif [ "$last_verdict" = "blocked" ] && [ "$prior" -ge "$max" ]; then
      refuse "the latest impl review is blocked after $prior fix cycles (the budget is $max)" \
        "stop and escalate to the user with the open blockers (Andon Cord)"
    elif [ "$last_verdict" != "clean" ]; then
      refuse "the latest impl review is $last_verdict ($cmd publishes reviewed code only)" \
        "fix the blockers, validate, then $brief_fix"
    elif [ "$last_head" != "$head" ]; then
      refuse "the latest clean impl review covers ${last_head:0:12}, not the current HEAD ${head:0:12} (commits after a review need their own pass)" \
        "$brief_fix"
    fi
    # While a point waited, reviews left it out. Once it is to be fixed, a clean one from before does not cover it.
    local unfixed
    unfixed=$(jq -r --argjson rethinks "$(rethinks_of "$root")" '([.reviews | to_entries[] | select(.value.target == "impl") | .key] | last) as $last
      | [.reviews[].points // [] | .[]] as $points
      | $rethinks | group_by(.about) | map(last | select(.next == "fix" and .reviews > $last) | .about | select(. as $a | $points | index([$a]))) | first // ""' "$state_file")
    [ -z "$unfixed" ] || refuse "there is no review since it was decided to fix $(shell_quote "$unfixed") ($cmd publishes reviewed code only)" \
      "fix it, validate, then $brief_fix"
  fi
}

cmd_push() {
  require_jq
  local root_arg="$PWD" force="false"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --force-with-lease) force="true"; shift ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local root state_file
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || refuse "no active work order in $root (push applies a work order's checks)" \
    "push with git push only if the user asked for it; inside the factory, start a work order first"

  local branch push_count max_pushes again
  branch=$(jq -r '.branch' "$state_file")
  push_count=$(jq -r '.push_count // 0' "$state_file")
  max_pushes=$(jq -r '.max_pushes // 6' "$state_file")
  again="\"$GATE_SELF\" push --root \"$root\""
  local force_again="$again --force-with-lease"
  [ "$force" = "false" ] || again="$force_again"

  require_publishable "$root" "$state_file" push "$again"

  [ "$push_count" -lt "$max_pushes" ] || refuse "the push budget is used up ($push_count of $max_pushes pushes)" \
    "stop and escalate to the user (Andon Cord)"

  if [ "$force" = "true" ]; then
    # Ask the remote: a clone without origin/HEAD can only guess its default branch.
    local remote_default
    remote_default=$(git -C "$root" ls-remote --symref origin HEAD) || \
      refuse "could not ask origin for its default branch (which is never force-pushed)" "fix the cause shown above, then run $again"
    remote_default=$(printf '%s\n' "$remote_default" | sed -n 's|^ref: refs/heads/\(.*\)[[:space:]]HEAD$|\1|p')
    [ -n "$remote_default" ] || refuse "origin names no default branch (which is never force-pushed)" \
      "ask the user to set a default branch on origin, then run $again"
    if [ "$branch" = "$(jq -r '.base // ""' "$state_file")" ] || [ "$branch" = "$remote_default" ]; then
      refuse "--force-with-lease would rewrite $branch (it is the base or default branch, which others build on)" \
        "move the commits to a feature branch and start a new work order for it"
    fi
    # The lease alone trusts the last fetch; --force-if-includes also requires that this
    # branch once contained the remote tip, so a fetched but unmerged commit is safe too.
    git -C "$root" push -u --force-with-lease --force-if-includes origin "$branch" >&2 || \
      refuse "git push --force-with-lease failed (the push was not counted)" \
        "git fetch origin, then bring any commit on origin/$branch that you do not have into $branch, or fix the other cause shown above, then run $again"
  elif ! git -C "$root" push -u origin "$branch" >&2; then
    if git -C "$root" rev-parse --verify -q "refs/remotes/origin/$branch" >/dev/null \
      && ! git -C "$root" merge-base --is-ancestor "refs/remotes/origin/$branch" HEAD; then
      refuse "git push failed and $branch no longer contains origin/$branch (the push was not counted)" \
        "if you rebased $branch on purpose, run $force_again; otherwise bring the commits on origin/$branch into $branch, then run $again"
    fi
    refuse "git push failed (the push was not counted)" "fix the cause shown above, then run $again"
  fi
  local head_now now tmp="$state_file.tmp.$$"
  head_now=$(git -C "$root" rev-parse HEAD)
  now=$(iso_now)
  jq --arg head "$head_now" --arg now "$now" \
    '.push_count = ((.push_count // 0) + 1) | .last_pushed = $head | .updated_at = $now' \
    "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
  echo "push: pushed $branch at ${head_now:0:12} to origin ($((push_count + 1)) of $max_pushes pushes)."
}

# Refuses unless pull request $1, by author $2, belongs to the gh user. Sets GH_USER.
require_own_pr() {
  GH_USER=$(gh api user --jq '.login' 2>/dev/null) || GH_USER=""
  [ -n "$GH_USER" ] || refuse "could not tell which GitHub user you are (PR $1 may belong to someone else)" \
    "run gh auth status and fix what it reports, then run $3"
  [ "$2" = "$GH_USER" ] || refuse "PR $1 belongs to $2, not $GH_USER (it is theirs to change)" \
    "ask the user before touching it"
}

cmd_pr() {
  require_jq
  local root_arg="$PWD" title="" body=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --title) title="$2"; shift 2 ;;
      --body-file) body="$2"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local root state_file
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || refuse "no active work order in $root (pr applies a work order's checks)" \
    "open the pull request with gh only if the user asked for it; inside the factory, start a work order first"

  # gh would otherwise act on the repository GH_REPO names instead of the one at --root.
  unset GH_REPO
  [ ! -f "$body" ] || body="$(cd "$(dirname "$body")" && pwd -P)/$(basename "$body")"
  local again="\"$GATE_SELF\" pr --root \"$root\"${title:+ --title $(shell_quote "$title")} --body-file $(shell_quote "${body:-<file>}")"
  require_publishable "$root" "$state_file" pr "$again"
  local head last_pushed
  head=$(git -C "$root" rev-parse HEAD)
  last_pushed=$(jq -r '.last_pushed // ""' "$state_file")
  [ "$last_pushed" = "$head" ] || refuse "push has not published the current HEAD ${head:0:12} (the pull request would describe other code)" \
    "run \"$GATE_SELF\" push --root \"$root\", then run $again"

  local section missing=""
  [ -f "$body" ] || refuse "no body file at '$body' (the pull request body is read from a file)" \
    "write the body to a file with ## Summary, ## Validation and ## Inspection, then run $again"
  for section in Summary Validation Inspection; do
    grep -q "^## $section[[:space:]]*$" "$body" || missing="${missing:+$missing, }## $section"
  done
  [ -z "$missing" ] || refuse "the body has no $missing heading (readers need what changed, how it was validated and who reviewed it)" \
    "add $missing to $body, then run $again"

  # What was decided, replaced or cut goes into the text whatever the body says.
  local decisions shrunk order_base
  order_base=$(jq -r '.base' "$state_file")
  decisions=$(rethinks_of "$root" | jq -r '.[] | select(.may_drop or (.text | startswith(", the user said"))) | "- \(.about) (\(.next)\(.text))"')
  shrunk=$(shrunk_tests "$root" "$(git -C "$root" merge-base "refs/remotes/origin/$order_base" HEAD 2>/dev/null || git -C "$root" merge-base "$order_base" HEAD 2>/dev/null)")
  if [ -n "$decisions$shrunk" ]; then
    {
      cat "$body"
      printf '\n## Removed, replaced or decided\n\nWritten by the gate from what the agent recorded. It cannot prove that the user said it.\n\n'
      [ -z "$decisions" ] || printf '%s\n' "$decisions"
      [ -z "$shrunk" ] || printf -- '- Test file that loses lines: `%s`\n' "${shrunk//$'\n'/\`, \`}"
    } > "$root/.factory/pr-body-sent.md"
    body="$root/.factory/pr-body-sent.md"
  fi

  command -v gh >/dev/null 2>&1 || refuse "gh is not installed (pr opens the pull request with it)" \
    "ask the user to install gh and run gh auth login, then run $again"
  local pr_json number="" url=""
  if ! pr_json=$(lookup_branch_pr "$root"); then
    echo "$pr_json" >&2
    refuse "could not look up the branch's pull request (it may exist or belong to someone else)" \
      "fix the cause shown above, then run $again"
  fi

  local done_line
  if [ "$(printf '%s' "$pr_json" | jq -r '.state // ""')" = "OPEN" ]; then
    local author
    number=$(printf '%s' "$pr_json" | jq -r '.number')
    url=$(printf '%s' "$pr_json" | jq -r '.url')
    author=$(printf '%s' "$pr_json" | jq -r '.author.login')
    require_own_pr "$number" "$author" "$again"
    set -- --body-file "$body"
    [ -z "$title" ] || set -- "$@" --title "$title"
    (cd "$root" && gh pr edit "$number" "$@" >&2) || \
      refuse "gh pr edit failed (PR $number was not updated)" "fix the cause shown above, then run $again"
    done_line="pr: updated PR $number ($url)."
  else
    [ -n "$title" ] || refuse "no title (this branch has no open pull request, so pr opens one)" \
      "run $again --title '<title>'"
    local base stakes mode bad_config kind="PR"
    bad_config=$(unreadable_config "$root")
    [ -z "$bad_config" ] || refuse "$bad_config is unreadable (it decides whether the pull request opens as a draft)" \
      "ask the user to repair or remove $bad_config, then run $again"
    base=$(jq -r '.base' "$state_file")
    stakes=$(jq -r '.stakes_floor // .stakes // "standard"' "$state_file")
    mode=$(jq -r '.mode // "full"' "$state_file")
    set -- --base "$base" --title "$title" --body-file "$body"
    if [ "$mode" = "no-auto-ship" ] || ! can_auto_ship "$stakes" "$(load_config_json "$root")"; then
      set -- "$@" --draft
      kind="draft PR"
    fi
    url=$(cd "$root" && gh pr create "$@") || \
      refuse "gh pr create failed (no pull request was recorded)" "fix the cause shown above, then run $again"
    url=$(printf '%s\n' "$url" | grep -oE 'https://[^ ]+/pull/[0-9]+' | tail -n 1 || true)
    number="${url##*/}"
    [ -n "$number" ] || refuse "gh pr create printed no pull request URL (its number was not recorded)" \
      "run $again, which finds the pull request if it was opened"
    done_line="pr: opened $kind $number ($url)."
  fi

  local tmp="$state_file.tmp.$$"
  jq --argjson number "$number" --arg now "$(iso_now)" '.pr_number = $number | .unrecorded_pr = null | .updated_at = $now' \
    "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
  echo "$done_line"
}

# Records the pull request and how its merge went ($2 = started, rejected, queued,
# merged, or outside when it was merged without this command).
record_merge() {
  local state_file="$1" tmp="$1.tmp.$$"
  jq --arg result "$2" --argjson number "$3" --arg method "$4" --arg head "$5" --arg now "$(iso_now)" \
    '.pr_number = $number | .merge = {result: $result, pr: $number, method: (if $method != "" then $method else .merge.method end), head: $head, at: $now} | .updated_at = $now' \
    "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
}

# Refuses unless the pull request in $1 is the work order's own: its branch $2, the gh user's,
# and at a known commit. Nothing is merged or closed before this passes. $4 is the merge command.
require_order_pr() {
  local pr_json="$1" branch="$2" root="$3" again="$4" number pr_branch author pr_head
  number=$(printf '%s' "$pr_json" | jq -r '.number // ""')
  pr_branch=$(printf '%s' "$pr_json" | jq -r '.headRefName // ""')
  author=$(printf '%s' "$pr_json" | jq -r '.author.login // ""')
  pr_head=$(printf '%s' "$pr_json" | jq -r '.headRefOid // ""')
  [ "$pr_branch" = "$branch" ] || refuse "PR $number is for branch '$pr_branch', but the work order is for $branch (it is not this order's pull request)" \
    "run \"$GATE_SELF\" pr --root \"$root\" --title '<title>' --body-file '<file>', which records the order's own, then run $again"
  require_own_pr "$number" "$author" "$again"
  case "$number:$pr_head" in
    [0-9]*:[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;;
    *) refuse "GitHub gave no number or commit for the pull request (merge must know exactly what it merges)" \
         "check PR $number on GitHub, then run $again" ;;
  esac
}

# Archives and removes the order once GitHub reports its pull request $3 merged at commit $5.
# $7 is how it merged: merged or outside.
close_merged_order() {
  local root="$1" state_file="$2" pr_json="$3" method="$4" expected="$5" again="$6" result="$7" number merged_head base pr_base dest
  require_order_pr "$pr_json" "$(jq -r '.branch' "$state_file")" "$root" "$again"
  number=$(printf '%s' "$pr_json" | jq -r '.number')
  merged_head=$(printf '%s' "$pr_json" | jq -r '.headRefOid')
  [ -z "$expected" ] || [ "$merged_head" = "$expected" ] || refuse "PR $number merged at ${merged_head:0:12}, but the order is at ${expected:0:12} (closing it would drop the difference)" \
    "run \"$GATE_SELF\" pr --root \"$root\" --title '<title>' --body-file '<file>' to open a pull request for the later commits"
  base=$(jq -r '.base' "$state_file")
  pr_base=$(printf '%s' "$pr_json" | jq -r '.baseRefName // ""')
  [ "$pr_base" = "$base" ] || refuse "PR $number merged into '$pr_base', but the work order is for $base (the work may be missing from $base)" \
    "ask the user whether PR $number at $merged_head belongs in $pr_base and holds all the work; if so, run \"$GATE_SELF\" archive --root \"$root\" && \"$GATE_SELF\" clean --root \"$root\""
  [ -n "$expected" ] || refuse "PR $number merged at ${merged_head:0:12}, but the local branch $(jq -r '.branch' "$state_file") is gone (it may have held later commits)" \
    "ask the user to confirm that PR $number at $merged_head holds all the work, then run \"$GATE_SELF\" archive --root \"$root\" && \"$GATE_SELF\" clean --root \"$root\""
  record_merge "$state_file" "$result" "$number" "$method" "$merged_head"
  dest=$(cmd_archive --root "$root")
  [ -s "$dest" ] || refuse "the archive of the work order was not written (.factory/ was kept)" "fix the cause shown above, then run $again"
  cmd_clean --root "$root"
  echo "merge: merged PR $number ($(printf '%s' "$pr_json" | jq -r '.url // ""'))."
  echo "merge: archived the work order to $dest and removed .factory/."
}

cmd_merge() {
  require_jq
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local root state_file
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || refuse "no active work order in $root (merge applies a work order's checks)" \
    "start a work order, which adopts the open pull request, or ask the user to merge it on GitHub"
  require_readable_state "$state_file"
  unset GH_REPO

  local again="\"$GATE_SELF\" merge --root \"$root\"" branch head pr_json pr_error="" number url state remote_head selector
  branch=$(jq -r '.branch' "$state_file")
  head=$(git -C "$root" rev-parse HEAD)
  # Look up the order's pull request, never that of whatever branch is checked out.
  selector=$(jq -r '.pr_number // .branch' "$state_file")
  pr_json=$(lookup_branch_pr "$root" "$selector") || { pr_error="$pr_json"; pr_json='null'; }
  number=$(printf '%s' "$pr_json" | jq -r '.number // ""')
  url=$(printf '%s' "$pr_json" | jq -r '.url // ""')
  state=$(printf '%s' "$pr_json" | jq -r '.state // ""')
  remote_head=$(printf '%s' "$pr_json" | jq -r '.headRefOid // ""')

  # Already merged (by a merge queue, or a run that was cut short): only the closeout is left.
  if [ "$state" = "MERGED" ]; then
    local expected
    # Only the branch shows where the work ended: a recorded commit may be older than what was lost with it.
    expected=$(git -C "$root" rev-parse --verify -q "refs/heads/$branch") || expected=""
    # A merge this command started or queued is its own. Any other was made without its checks.
    local result=outside
    case "$(jq -r '.merge.result // ""' "$state_file")" in started|queued|merged) result=merged ;; esac
    close_merged_order "$root" "$state_file" "$pr_json" "" "$expected" "$again" "$result"
    return 0
  fi

  require_publishable "$root" "$state_file" merge "$again"
  if [ -n "$pr_error" ]; then
    echo "$pr_error" >&2
    refuse "could not look up the pull request (its state must be fresh)" "fix the cause shown above, then run $again"
  fi
  case "$state" in
    OPEN) ;;
    "") refuse "$branch has no pull request (merge merges the one pr opened)" \
          "run \"$GATE_SELF\" pr --root \"$root\" --title '<title>' --body-file '<file>', then run $again" ;;
    *) refuse "PR $number is closed (someone decided not to merge it)" \
         "ask the user whether to reopen it (gh pr reopen $number), then run $again" ;;
  esac
  require_order_pr "$pr_json" "$branch" "$root" "$again"
  [ "$remote_head" = "$head" ] || refuse "PR $number is at ${remote_head:0:12} on GitHub, not at HEAD ${head:0:12} (merge publishes the reviewed commit only)" \
    "run \"$GATE_SELF\" push --root \"$root\", then run $again"
  local base pr_base
  base=$(jq -r '.base' "$state_file")
  pr_base=$(printf '%s' "$pr_json" | jq -r '.baseRefName')
  [ "$pr_base" = "$base" ] || refuse "PR $number targets $pr_base, but the work order was reviewed against $base (merging would publish another range)" \
    "ask the user which base is right; gh pr edit $number --base $base sets it back, then run $again"
  local mergeable draft
  mergeable=$(printf '%s' "$pr_json" | jq -r '.mergeable // ""')
  draft=$(printf '%s' "$pr_json" | jq -r '.isDraft | tostring')
  case "$mergeable" in
    MERGEABLE|UNKNOWN) ;; # UNKNOWN: GitHub is still computing it, and rejects the merge itself if it conflicts
    CONFLICTING) refuse "PR $number conflicts with $base (GitHub cannot merge it)" \
      "run git fetch origin and merge origin/$base into $branch, resolve the conflicts, validate, review and push, then run $again" ;;
    *) refuse "GitHub gave no mergeable state for PR $number (got '$mergeable')" "check PR $number on GitHub, then run $again" ;;
  esac
  case "$draft" in
    true|false) ;;
    *) refuse "GitHub did not say whether PR $number is a draft (got '$draft')" "check PR $number on GitHub, then run $again" ;;
  esac

  local repo checks failing running passed workflows method=""
  repo=$(gh_read "$root" repo view --json owner,squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed) || {
    echo "$repo" >&2
    refuse "could not read the repository's merge settings (merge picks an allowed method)" "fix the cause shown above, then run $again"
  }
  [ "$(printf '%s' "$repo" | jq -r 'type == "object" and (.owner | type) == "object"' 2>/dev/null)" = "true" ] || \
    refuse "gh repo view printed no settings for the repository (merge picks an allowed method)" \
      "run gh repo view --json owner,squashMergeAllowed to see what is wrong, then run $again"
  checks=$(gh_read "$root" pr checks "$number" --json name,bucket) || {
    case "$checks" in
      *"no checks reported"*) checks='[]' ;;
      *) echo "$checks" >&2
         refuse "could not read the checks on PR $number (they must be green)" "fix the cause shown above, then run $again" ;;
    esac
  }
  [ "$(printf '%s' "$checks" | jq -r 'type == "array" and all(.[]; type == "object")' 2>/dev/null)" = "true" ] || \
    refuse "gh pr checks printed no list of checks for PR $number (that is not a green result)" \
      "run gh pr checks $number to see what is wrong, then run $again"
  # "<how many>:<their names>", so a check without a name still counts.
  local summary='"\(length):\(map(.name // "" | tostring | if . == "" then "(unnamed)" else . end) | join(", "))"'
  failing=$(printf '%s' "$checks" | jq -r "map(select(.bucket == \"fail\" or .bucket == \"cancel\")) | $summary")
  running=$(printf '%s' "$checks" | jq -r "map(select(.bucket | IN(\"pass\", \"skipping\", \"fail\", \"cancel\") | not)) | $summary")
  passed=$(printf '%s' "$checks" | jq -r "map(select(.bucket == \"pass\")) | $summary")
  [ "$failing" = "0:" ] || refuse "checks on PR $number failed or were cancelled: ${failing#*:} (merge needs green checks)" \
    "fix ${failing#*:} (procedures/10-pack.md, Step 4), then run $again"
  [ "$running" = "0:" ] || refuse "checks on PR $number are still running: ${running#*:} (merge needs green checks)" \
    "wait for ${running#*:} to finish (gh pr checks $number --watch), then run $again"
  case "$passed" in
    [1-9]*) ;;
    *)
      # No check passed. That is fine only on your own repository with no workflows to run.
      workflows=$(git -C "$root" ls-tree -r --name-only HEAD -- .github/workflows) || workflows="unreadable"
      if [ "$(printf '%s' "$checks" | jq 'length')" != "0" ] || [ -n "$workflows" ] \
        || [ "$(printf '%s' "$repo" | jq -r '.owner.login')" != "$GH_USER" ]; then
        refuse "no check has passed on PR $number (an empty result is not a green one)" \
          "wait for the checks to start and pass (gh pr checks $number --watch), then run $again"
      fi ;;
  esac
  method=$(printf '%s' "$repo" | jq -r 'if .squashMergeAllowed == true then "squash" elif .mergeCommitAllowed == true then "merge" elif .rebaseMergeAllowed == true then "rebase" else "" end')
  [ -n "$method" ] || refuse "the repository allows no merge method (squash, merge and rebase are all off)" \
    "ask the user to allow a merge method in the repository settings, then run $again"

  # Recorded first: gh may delete the branch and switch away, after which only this finds the pull request.
  record_merge "$state_file" started "$number" "$method" "$head"
  local readied=""
  if [ "$draft" = "true" ]; then
    (cd "$root" && gh pr ready "$number" >&2) || {
      record_merge "$state_file" rejected "$number" "$method" "$head"
      refuse "gh pr ready failed (PR $number is still a draft)" "fix the cause shown above, then run $again"
    }
    readied=". PR $number was a draft and is now ready for review (gh pr ready $number --undo puts it back)"
  fi
  local merge_out failed="false"
  set -- pr merge "$number" "--$method" --match-head-commit "$head"
  merge_out=$(cd "$root" && gh "$@" --delete-branch 2>&1) || failed="true"
  case "$failed $merge_out" in
    # gh refuses to delete the branch of a queued pull request, so queue it without that.
    "true "*"merge queue enabled"*) failed="false"; merge_out=$(cd "$root" && gh "$@" 2>&1) || failed="true" ;;
    "true "*"already queued to merge"*) failed="false" ;;
  esac
  [ -z "$merge_out" ] || printf '%s\n' "$merge_out" >&2

  # gh can fail after the merge landed, and succeed without merging: GitHub's state decides.
  pr_json=$(lookup_branch_pr "$root" "$number") || {
    echo "$pr_json" >&2
    refuse "could not confirm whether PR $number merged" "fix the cause shown above, then run $again, which only closes the order if it did"
  }
  state=$(printf '%s' "$pr_json" | jq -r '.state // ""')
  if [ "$state" = "MERGED" ]; then
    close_merged_order "$root" "$state_file" "$pr_json" "$method" "$head" "$again" merged
  elif [ "$failed" = "true" ]; then
    record_merge "$state_file" rejected "$number" "$method" "$head"
    refuse "GitHub did not merge PR $number (its message is above)" "fix that, then run $again$readied"
  elif [ "$state" = "OPEN" ]; then
    # A queue merges by its own method, whatever was asked for.
    record_merge "$state_file" queued "$number" queue "$head"
    echo "merge: PR $number is queued, not merged yet ($url). Next: when GitHub has merged it, run $again to close the order."
  else
    refuse "PR $number is neither merged nor open after the merge (GitHub says '$state')" "check PR $number on GitHub, then run $again"
  fi
}

# Prints why command $1 needs a person's approval before it runs the gate's own merge, or nothing.
# A guard rail for ordinary invocations, not a security boundary: it matches loosely and asks
# whenever it cannot tell. It does not chase commands built to get past it.
merge_approval_reason() {
  local cmd="$1" flat rest root="" state_file mode stakes bad_config
  local word='(^|[^A-Za-z0-9_./-])merge([^A-Za-z0-9_./-]|$)'
  local redir='([[:space:]]*[0-9&]*[<>]+&?[[:space:]]*[^[:space:]<>]+)*'
  local script='(factory-gate\.sh|[$][^[:space:]]*|[$][(][^)]*[)][^[:space:]]*|`[^`]*`[^[:space:]]*)'
  local others='init|set-stakes|advance|next|status|validate|stamp-fail|brief|record-review|rethink|push|pr|repin-inspect|check-cmd|session-start|archive|clean'
  local git_merge='(^|[[:space:];&|(])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+merge([[:space:];&|)]|$)'
  # Without quotes and line breaks, every ordinary spelling looks the same. Then drop plain git
  # merges and the gate's other commands, whose arguments may well say "merge".
  flat=$(printf '%s' "$cmd" | LC_ALL=C tr -d "\"'\\\\" | LC_ALL=C tr '\n\t' '  ')
  rest=$(printf '%s\n' "$flat" | LC_ALL=C sed -E "s/$git_merge/ /g; s/$script$redir[[:space:]]+($others)([[:space:];&|)]|\$)/ /g")
  [[ "$rest" =~ $word ]] || return 0
  # The script may be named, or run through a variable or a substitution.
  [[ "$rest" == *factory-gate.sh* || "$rest" =~ $script$redir[[:space:]]+merge([^A-Za-z0-9_./-]|$) ]] || return 0

  approval_line() { echo "Factory: this merge needs a person's approval ($1). Next: approve it, or have the user run the command in their own terminal."; }
  case "$flat" in
    *GIT_DIR*|*GIT_WORK_TREE*|*GIT_COMMON_DIR*) approval_line "the command sets which repository git uses"; return 0 ;;
  esac
  # Exactly one merge with its own --root, and no other --root that could be the one that counts.
  rest=$(printf '%s\n' "$rest" | LC_ALL=C sed -E 's/merge[[:space:]]+--root([[:space:]]|$)/ /')
  if [[ "$rest" =~ $word || "$rest" == *--root* ]]; then
    approval_line "the hook cannot tell which --root it is for"
    return 0
  fi
  local literal='--root[[:space:]]+("([^"$`\\]*)"|'"'([^']*)'"'|([A-Za-z0-9_/.@%+:,-]+))([[:space:];&|)<>]|$)'
  [[ "$cmd" =~ $literal ]] && root="${BASH_REMATCH[2]}${BASH_REMATCH[3]}${BASH_REMATCH[4]}"
  case "$root" in
    /*) root=$(resolve_root "$root") ;;
    *) approval_line "its --root is not a literal absolute path"; return 0 ;;
  esac
  state_file="$root/.factory/state.json"
  mode=$(jq -r '.mode // "full"' "$state_file" 2>/dev/null) || mode=""
  stakes=$(jq -r '.stakes_floor // .stakes // ""' "$state_file" 2>/dev/null) || stakes=""
  if [ -z "$mode" ] || [ -z "$stakes" ]; then
    approval_line "no readable work order at $root"
    return 0
  fi
  bad_config=$(unreadable_config "$root")
  if [ -n "$bad_config" ]; then
    approval_line "$bad_config is unreadable"
    return 0
  fi
  if [ "$mode" != "full" ] || ! can_auto_ship "$stakes" "$(load_config_json "$root")"; then
    approval_line "stakes $stakes, mode $mode, or auto_ship is off"
  fi
}

# The hook does not police raw git and gh commands, with this one exception: inside a work order a raw merge would
# skip the gate's merge and its checks. Prints why command $2, run from directory $1, is denied and what to do
# instead, or nothing. It does not parse the command: any text that holds a merge counts, whatever is around it, so a
# mere mention does too. With no order in $1 it says nothing, wherever the command goes: the owner accepted that.
raw_merge_reason() {
  local root state_file mode merge flat
  # Quotes and backslashes go, line breaks become spaces: every ordinary spelling then looks the same.
  flat=" $(printf '%s' "$2" | LC_ALL=C tr -d "\"'\\\\" | LC_ALL=C tr '\n\t' '  ') "
  local pr_merge='[^[:alnum:]_]gh[[:space:]](.*[[:space:]])?pr[[:space:]]+(-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?[[:space:]]+)*merge[^[:alnum:]_-]'
  if ! [[ "$flat" =~ $pr_merge ]]; then
    [[ "$flat" == *gh*api*/pulls/* && "$flat" == *gh*api*/merge* ]] || return 0
  fi

  root=$(resolve_root "$1")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || return 0

  merge="$(shell_quote "$GATE_SELF") merge --root $(shell_quote "$root")"
  mode=$(jq -r '.mode // "full"' "$state_file" 2>/dev/null) || mode=""
  local by_hand="stop and give the user this command to run in their own terminal:"
  local why="it skips the checks of the work order here" next="run $merge, which merges only this work order's pull request"
  local fallback=" If you meant another pull request, or the gate refuses because it is someone else's or because the repository has no checks that could pass, $by_hand (cd $(shell_quote "$root") && gh pr merge <number>)."
  # A directory, a repository or a URL in the command: it may be for another repository than this one.
  local elsewhere='[^[:alnum:]_-](cd|pushd)[[:space:]]|[[:space:]]-[[:alpha:]]*[CR]|--repo|GH_REPO|GIT_DIR|GIT_WORK_TREE|/pulls?/'
  if [[ "$flat" =~ $elsewhere ]]; then
    why="it may be aimed at another repository, and the gate's merge here merges only this work order's pull request"
    next="if you meant this order's pull request, run $merge"
    fallback=" If you meant another repository's, do not run that: use the gate's merge in a checkout of that repository that has its own work order, or $by_hand gh pr merge <number> --repo <owner>/<repo>."
  elif [ "$mode" = "local-only" ] || [ "$mode" = "plan-only" ]; then
    why="mode is $mode: the user asked for nothing to be published"
    next="ask the user before publishing; if they agree, start a new order with --mode no-auto-ship, then run $merge"
    fallback=""
  elif ! check_stamp_fresh "$root"; then
    why="the validation stamp of the work order here is stale, and only validated code is merged"
    next="run validation (procedures/08-validate.md), then run $merge, which merges only this work order's pull request"
  fi
  echo "Factory: this command holds a raw pull request merge ($why). Next: $next.$fallback If the command only mentions a merge, put that text in a file."
}

# The hook's verdict on a shell command: allow, ask before a gate merge that a person has to approve, or deny a
# raw merge inside a work order. push, pr and merge check what they publish themselves.
cmd_check_cmd() {
  require_jq
  local cwd="$PWD" cmd=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --cwd) cwd="$2"; shift 2 ;;
      --cmd) cmd="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  if [ "${FACTORY_SKIP_GATE:-}" = "1" ]; then
    jq -n '{decision:"allow",reason:""}'
    exit 0
  fi

  local approval unread="Factory: this merge may need a person's approval (the hook could not read the command). Next: approve it, or have the user run the command in their own terminal."
  local raw decision=allow
  approval=$(merge_approval_reason "$cmd") || approval="$unread"
  [ -z "$approval" ] || decision=ask
  raw=$(raw_merge_reason "$cwd" "$cmd")
  [ -z "$raw" ] || { decision=deny; approval="$raw"; }
  jq -n --arg d "$decision" --arg r "$approval" '{decision: $d, reason: $r}'
}

cmd_session_start() {
  require_jq
  local cwd="$PWD" user_input=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --cwd) cwd="$2"; shift 2 ;;
      --user-input) user_input="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  # Suppress completely for dispatched Orca workers / subagents
  if [ -n "${ORCA_DISPATCH_ID:-}" ] || [ -n "${ORCA_TASK_ID:-}" ] || [ -n "${ORCA_WORKER_ID:-}" ] \
     || [ -n "${ORCA_AGENT_WORKER:-}" ] || [ "${FACTORY_SUPPRESS_SESSION_START:-}" = "1" ]; then
    exit 0
  fi
  # Not a pipe: grep -q stops at the match, and under pipefail the cut-off writer would read as "no match".
  if grep -qiE '(Task ID:|Dispatch ID:|Your task ID is|Your dispatch ID is|FACTORY_SUPPRESS_SESSION_START)' <<< "$user_input"; then
    exit 0
  fi

  local root state_file
  root=$(resolve_root "$cwd")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || exit 0

  local task tier stakes expected_branch actual_branch step stamp_state="stale"
  task=$(jq -r '.task // ""' "$state_file")
  tier=$(jq -r '.tier // 2' "$state_file")
  stakes=$(jq -r '.stakes // "standard"' "$state_file")
  expected_branch=$(jq -r '.branch // ""' "$state_file")
  step=$(jq -r '.current_step // "order"' "$state_file")
  actual_branch=$(current_branch_of "$root")
  if check_stamp_fresh "$root"; then stamp_state="clean"; fi

  local warnings=""
  if [ -n "$expected_branch" ] && [ "$actual_branch" != "$expected_branch" ]; then
    warnings="${warnings}WARNING: branch mismatch (actual=${actual_branch}, expected=${expected_branch}).\n"
  fi
  if [ -n "$(git -C "$root" status --porcelain 2>/dev/null || true)" ]; then
    warnings="${warnings}Note: uncommitted changes present in working tree.\n"
  fi

  local log_tail=""
  if [ -f "$root/.factory/log.md" ]; then
    log_tail=$(tail -n 6 "$root/.factory/log.md")
  fi

  printf '# Active Factory Work Order\n'
  printf 'Task: %s\n' "$task"
  printf 'Branch: %s | Tier: %s | Stakes: %s | Step: %s | Stamp: %s\n' "$actual_branch" "$tier" "$stakes" "$step" "$stamp_state"
  printf 'Traveler: %s/.factory/state.json' "$root"
  [ -f "$root/.factory/spec.md" ] && printf ' | Spec: %s/.factory/spec.md' "$root"
  [ -f "$root/.factory/log.md" ] && printf ' | Log: %s/.factory/log.md' "$root"
  printf '\n'
  if [ -n "$warnings" ]; then
    printf '%b' "$warnings"
  fi
  skipped_gate_notes "$root" "$state_file"
  if [ -n "$log_tail" ]; then
    printf 'Recent log:\n%s\n' "$log_tail"
  fi
}

# Prints a note when the order's pull request merged without the gate's merge command, or nothing.
outside_merge_note() {
  local root="$1" state_file="$2" result number="" recorded branch pr_json merged_head
  result=$(jq -r '.merge.result // ""' "$state_file")
  branch=$(jq -r '.branch // ""' "$state_file")
  case "$result" in
    started|queued|merged) return 0 ;;
    outside)
      number=$(jq -r '.merge.pr' "$state_file")
      merged_head=$(jq -r '.merge.head' "$state_file") ;;
    *)
      recorded=$(jq -r '.pr_number // ""' "$state_file")
      if ! pr_json=$(lookup_branch_pr "$root" "${recorded:-$branch}"); then
        [ -z "$recorded" ] || echo "Note: could not check how PR $recorded was merged ($(printf '%s' "$pr_json" | tr '\n' ' ')). Next: check it on GitHub."
        return 0
      fi
      [ "$(printf '%s' "$pr_json" | jq -r '.state // ""')" = "MERGED" ] || return 0
      number=$(printf '%s' "$pr_json" | jq -r '.number')
      merged_head=$(printf '%s' "$pr_json" | jq -r '.headRefOid // ""')
      # Found by branch name only, it may be an older pull request of a reused name.
      [ -n "$recorded" ] || [ "$merged_head" = "$(git -C "$root" rev-parse --verify -q "refs/heads/$branch")" ] || return 0 ;;
  esac
  echo "Note: PR $number merged at ${merged_head:0:12} without the gate's merge (its checks and approval ask did not apply). Next: nothing to undo here; mention it in the report and in /kaizen."
}

cmd_archive() {
  require_jq
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root common_dir archive_dir branch slug order_id dest
  root=$(resolve_root "$root_arg")
  common_dir=$(git -C "$root" rev-parse --git-common-dir)
  case "$common_dir" in
    /*) ;;
    *) common_dir="$root/$common_dir" ;;
  esac
  archive_dir="$common_dir/factory-archive"
  mkdir -p "$archive_dir"
  if [ -f "$root/.factory/state.json" ]; then
    branch=$(jq -r '.branch // empty' "$root/.factory/state.json")
    order_id=$(jq -r '.id // empty' "$root/.factory/state.json")
  else
    branch=""
    order_id=""
  fi
  [ -n "$branch" ] || branch=$(current_branch_of "$root")
  [ -n "$order_id" ] || order_id="$(date -u +%Y%m%dT%H%M%SZ)-$$"
  slug=$(printf '%s' "$branch" | tr '/ ' '--' | tr -cd 'a-zA-Z0-9._-')
  dest="$archive_dir/${order_id}-${slug}.md"
  local suffix=1
  while [ -e "$dest" ]; do
    dest="$archive_dir/${order_id}-${slug}-${suffix}.md"
    suffix=$((suffix + 1))
  done

  local note=""
  if [ -f "$root/.factory/state.json" ]; then
    # Never let a note stop the archive.
    note=$(outside_merge_note "$root" "$root/.factory/state.json" 2>/dev/null) || note=""
  fi
  [ -z "$note" ] || printf '%s\n' "$note" >&2

  {
    printf '# Work Order Archive (%s)\n\n' "$(iso_now)"
    [ -z "$note" ] || printf '## Notes\n\n%s\n\n' "$note"
    if [ -f "$root/.factory/state.json" ]; then
      printf '## State\n\n```json\n'
      cat "$root/.factory/state.json"
      printf '\n```\n\n'
    fi
    if [ -f "$root/.factory/log.md" ]; then
      printf '## Log\n\n'
      cat "$root/.factory/log.md"
      printf '\n'
    fi
  } > "$dest"
  printf '%s\n' "$dest"
}

cmd_clean() {
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root
  root=$(resolve_root "$root_arg")
  rm -rf "$root/.factory"
}

case "$SUBCMD" in
  init) cmd_init "$@" ;;
  set-stakes) cmd_set_stakes "$@" ;;
  advance) cmd_advance "$@" ;;
  next) cmd_next "$@" ;;
  status) cmd_status "$@" ;;
  validate) cmd_validate "$@" ;;
  stamp-begin|stamp-clean) refuse "$SUBCMD is gone (it took the agent's word that the checks passed)" \
    "run \"$GATE_SELF\" validate --root '<repo>' --check '<command>', which runs the checks and writes the stamp" ;;
  stamp-fail) cmd_stamp_fail "$@" ;;
  brief) cmd_brief "$@" ;;
  record-review) cmd_record_review "$@" ;;
  rethink) cmd_rethink "$@" ;;
  push) cmd_push "$@" ;;
  pr) cmd_pr "$@" ;;
  merge) cmd_merge "$@" ;;
  repin-inspect) cmd_repin_inspect "$@" ;;
  check-cmd) cmd_check_cmd "$@" ;;
  session-start) cmd_session_start "$@" ;;
  archive) cmd_archive "$@" ;;
  clean) cmd_clean "$@" ;;
  *) usage ;;
esac
