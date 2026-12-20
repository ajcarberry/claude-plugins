#!/bin/bash
# factory-gate.sh — Deterministic traveler state machine, content-addressed
# tree-hash validation stamp, and Poka-Yoke push/PR/merge gate for the factory plugin.
set -euo pipefail

usage() {
  echo "Usage: factory-gate.sh <init|set-stakes|advance|next|status|stamp-begin|stamp-clean|record-review|check-cmd|session-start|archive|clean> [options]" >&2
  exit 2
}

[ $# -ge 1 ] || usage
SUBCMD="$1"
shift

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

route_for_tier() {
  case "$1" in
    1|2) echo '["order","test-first","build","validate","inspect","pack","ship"]' ;;
    3|4) echo '["order","spike","decision","blueprint","redline","test-first","build","validate","inspect","pack","ship"]' ;;
    *) echo '["order","test-first","build","validate","inspect","pack","ship"]' ;;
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
  cur_branch=$(git -C "$root" branch --show-current 2>/dev/null || echo "DETACHED")
  local line status s_tree s_head s_branch _ts
  line=$(head -n 1 "$stamp_file")
  read -r status s_tree s_head s_branch _ts <<< "$line"
  [ "$status" = "clean" ] && [ "$s_tree" = "$cur_tree" ] && [ "$s_head" = "$cur_head" ] && [ "$s_branch" = "$cur_branch" ]
}

cmd_init() {
  require_jq
  local root_arg="$PWD" task="" stakes="standard" tier="2" base=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --task) task="$2"; shift 2 ;;
      --stakes) stakes="$2"; shift 2 ;;
      --tier) tier="$2"; shift 2 ;;
      --base) base="$2"; shift 2 ;;
      *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
  done
  local rank
  rank=$(stakes_rank "$stakes")
  [ "$rank" -gt 0 ] || { echo "Invalid stakes: $stakes" >&2; exit 2; }

  local root
  root=$(resolve_root "$root_arg")
  migrate_legacy "$root"
  ensure_exclude "$root"
  mkdir -p "$root/.factory"

  local branch now route
  branch=$(git -C "$root" branch --show-current 2>/dev/null || echo "DETACHED")
  [ -n "$base" ] || base=$(default_branch_for "$root")
  now=$(iso_now)

  local state_file="$root/.factory/state.json"
  if [ -f "$state_file" ]; then
    local existing_floor existing_rank
    existing_floor=$(jq -r '.stakes_floor // .stakes // "low"' "$state_file")
    existing_rank=$(stakes_rank "$existing_floor")
    if [ "$rank" -lt "$existing_rank" ]; then
      stakes="$existing_floor"
      rank="$existing_rank"
    fi
  fi
  if [ "$stakes" = "high" ] && [ "$tier" -lt 4 ]; then
    tier="4"
  fi
  route=$(route_for_tier "$tier")

  local tmp="$state_file.tmp.$$"
  jq -n \
    --arg task "$task" \
    --arg stakes "$stakes" \
    --arg branch "$branch" \
    --arg base "$base" \
    --arg now "$now" \
    --argjson tier "$tier" \
    --argjson route "$route" \
    '{
      version: 1,
      task: $task,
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
      created_at: $now,
      updated_at: $now
    }' > "$tmp"
  mv "$tmp" "$state_file"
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
  local root state_file cur_floor cur_rank now
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || { echo "No active work order at $state_file" >&2; exit 1; }
  cur_floor=$(jq -r '.stakes_floor // .stakes // "low"' "$state_file")
  cur_rank=$(stakes_rank "$cur_floor")
  if [ "$new_rank" -lt "$cur_rank" ]; then
    echo "Cannot downgrade stakes floor from $cur_floor to $stakes" >&2
    exit 1
  fi
  now=$(iso_now)
  local tmp="$state_file.tmp.$$"
  jq --arg s "$stakes" --arg now "$now" \
    '.stakes = $s | .stakes_floor = $s | .tier = (if $s == "high" then 4 else .tier end) | .updated_at = $now' \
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
  now=$(iso_now)
  local tmp="$state_file.tmp.$$"
  jq --arg step "$step" --arg bump "$bump" --arg now "$now" '
    (if $step != "" then
      .completed_steps = ((.completed_steps + [.current_step]) | unique) |
      .current_step = $step
    else . end) |
    (if $bump == "review_cycles" then .review_cycles += 1
     elif $bump == "ci_cycles" then .ci_cycles += 1
     elif $bump == "push_count" then .push_count += 1
     else . end) |
    .updated_at = $now
  ' "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
  cat "$state_file"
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
    jq -n '{has_work_order:false,next_step:"order",procedure:"procedures/01-order.md"}'
    exit 0
  fi
  jq '
    .route as $r |
    (.route | index(.current_step)) as $idx |
    (if $idx != null and ($idx + 1) < ($r | length) then $r[$idx + 1] else "done" end) as $nxt |
    {
      has_work_order: true,
      current_step: .current_step,
      next_step: $nxt,
      tier: .tier,
      stakes: .stakes,
      budgets_ok: (.review_cycles < .max_review_cycles and .ci_cycles < .max_ci_cycles and .push_count < .max_pushes),
      review_cycles: .review_cycles,
      ci_cycles: .ci_cycles,
      push_count: .push_count
    }
  ' "$state_file"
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
  branch=$(git -C "$root" branch --show-current 2>/dev/null || echo "DETACHED")
  def_branch=$(default_branch_for "$root")
  dirty=$(git -C "$root" status --porcelain 2>/dev/null || true)
  head_sha=$(git -C "$root" rev-parse HEAD 2>/dev/null || echo "")
  tree_sha=$(git -C "$root" rev-parse 'HEAD^{tree}' 2>/dev/null || echo "")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] && has_order="true"
  if check_stamp_fresh "$root"; then stamp_fresh="true"; fi

  local cfg pr_json='null' gh_user=""
  cfg=$(load_config_json "$root")
  if [ "${FACTORY_TEST_OFFLINE:-0}" != "1" ] && command -v gh >/dev/null 2>&1; then
    gh_user=$(gh api user --jq '.login' 2>/dev/null || true)
    pr_json=$(cd "$root" && gh pr view --json number,url,state,isDraft,author,baseRefName,headRefName,headRefOid,mergeable 2>/dev/null || echo "null")
  fi

  local state_json='null'
  [ -f "$state_file" ] && state_json=$(cat "$state_file")

  jq -n \
    --arg root "$root" \
    --arg branch "$branch" \
    --arg default_branch "$def_branch" \
    --argjson dirty "$([ -n "$dirty" ] && echo true || echo false)" \
    --arg head "$head_sha" \
    --arg tree "$tree_sha" \
    --argjson has_work_order "$has_order" \
    --argjson stamp_fresh "$stamp_fresh" \
    --arg gh_user "$gh_user" \
    --argjson pr "$pr_json" \
    --argjson state "$state_json" \
    --argjson config "$cfg" \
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
      gh_user: $gh_user,
      pr: $pr,
      foreign_pr: (if $pr != null and $gh_user != "" then ($pr.author.login != $gh_user) else false end),
      pr_closed_or_merged: (if $pr != null then ($pr.state == "MERGED" or $pr.state == "CLOSED") else false end),
      state: $state,
      config: $config
    }'
}

cmd_stamp_begin() {
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root dirty tree head branch
  root=$(resolve_root "$root_arg")
  dirty=$(git -C "$root" status --porcelain 2>/dev/null || echo "err")
  if [ -n "$dirty" ]; then
    echo "stamp-begin: working tree is not clean — commit or stash changes before validating." >&2
    exit 1
  fi
  tree=$(git -C "$root" rev-parse 'HEAD^{tree}')
  head=$(git -C "$root" rev-parse HEAD)
  branch=$(git -C "$root" branch --show-current 2>/dev/null || echo "DETACHED")
  ensure_exclude "$root"
  mkdir -p "$root/.factory"
  printf '%s %s %s %s\n' "$tree" "$head" "$branch" "$(iso_now)" > "$root/.factory/validation-pending"
}

cmd_stamp_clean() {
  local root_arg="$PWD"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root pending dirty cur_tree cur_head cur_branch p_tree p_head p_branch _pts
  root=$(resolve_root "$root_arg")
  pending="$root/.factory/validation-pending"
  if [ ! -f "$pending" ]; then
    echo "stamp-clean: missing validation-pending snapshot — run stamp-begin first." >&2
    exit 1
  fi
  dirty=$(git -C "$root" status --porcelain 2>/dev/null || echo "err")
  if [ -n "$dirty" ]; then
    rm -f "$pending"
    echo "stamp-clean: working tree changed during validation — re-run validation on a clean tree." >&2
    exit 1
  fi
  cur_tree=$(git -C "$root" rev-parse 'HEAD^{tree}')
  cur_head=$(git -C "$root" rev-parse HEAD)
  cur_branch=$(git -C "$root" branch --show-current 2>/dev/null || echo "DETACHED")
  read -r p_tree p_head p_branch _pts < "$pending"
  if [ "$cur_tree" != "$p_tree" ] || [ "$cur_head" != "$p_head" ] || [ "$cur_branch" != "$p_branch" ]; then
    rm -f "$pending"
    echo "stamp-clean: HEAD/tree/branch changed during validation — re-run validation." >&2
    exit 1
  fi
  local stamp="$root/.factory/validation-stamp"
  local tmp="$stamp.tmp.$$"
  printf 'clean %s %s %s %s\n' "$cur_tree" "$cur_head" "$cur_branch" "$(iso_now)" > "$tmp"
  mv "$tmp" "$stamp"
  rm -f "$pending"
}

cmd_record_review() {
  require_jq
  local root_arg="$PWD" target="impl" provider="unknown" verdict="clean" blockers="0"
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) root_arg="$2"; shift 2 ;;
      --target) target="$2"; shift 2 ;;
      --provider) provider="$2"; shift 2 ;;
      --verdict) verdict="$2"; shift 2 ;;
      --blockers) blockers="$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  local root state_file head tree now
  root=$(resolve_root "$root_arg")
  state_file="$root/.factory/state.json"
  [ -f "$state_file" ] || { echo "No active work order" >&2; exit 1; }
  head=$(git -C "$root" rev-parse HEAD 2>/dev/null || echo "")
  tree=$(git -C "$root" rev-parse 'HEAD^{tree}' 2>/dev/null || echo "")
  now=$(iso_now)
  local tmp="$state_file.tmp.$$"
  jq --arg target "$target" --arg provider "$provider" --arg verdict "$verdict" \
     --argjson blockers "$blockers" --arg head "$head" --arg tree "$tree" --arg now "$now" \
    '.reviews += [{target:$target,provider:$provider,verdict:$verdict,blockers:$blockers,head:$head,tree:$tree,at:$now}] | .updated_at = $now' \
    "$state_file" > "$tmp"
  mv "$tmp" "$state_file"
}

# Parse shell command into JSON actions: [{kind:"push"|"pr"|"merge", target_dir:"..."}]
parse_cmd_actions() {
  local cwd="$1" cmd="$2"
  python3 -c '
import json, os, shlex, sys

cwd, cmd = sys.argv[1], sys.argv[2]

def split_segments(s):
    lex = shlex.shlex(s, posix=True)
    lex.whitespace_split = False
    lex.commenters = "#"
    # Preserve shell operators as standalone tokens
    lex.wordchars += "/.-_:=~@+%^{}[]$*,?"
    tokens = []
    try:
        tokens = list(lex)
    except ValueError:
        # Unbalanced quotes fallback: simple whitespace split
        return [s.split()]
    segs, cur = [], []
    i = 0
    while i < len(tokens):
        t = tokens[i]
        if t in (";", "\n"):
            if cur: segs.append(cur); cur = []
        elif t in ("&", "|"):
            if i + 1 < len(tokens) and tokens[i+1] == t:
                i += 1
            if cur: segs.append(cur); cur = []
        else:
            cur.append(t)
        i += 1
    if cur: segs.append(cur)
    return segs

def resolve_dir(base, target):
    if not target:
        return base
    target = os.path.expanduser(target)
    if os.path.isabs(target):
        return target
    return os.path.normpath(os.path.join(base, target))

cur_dir = cwd
actions = []

for seg in split_segments(cmd):
    if not seg:
        continue
    # Strip leading env assignments like FOO=bar (must NOT bypass gate)
    idx = 0
    while idx < len(seg) and "=" in seg[idx] and not seg[idx].startswith("-"):
        idx += 1
    seg = seg[idx:]
    if not seg:
        continue
    prog = os.path.basename(seg[0])
    if prog == "cd" and len(seg) >= 2:
        cur_dir = resolve_dir(cur_dir, seg[1])
        continue
    if prog == "git":
        tdir = cur_dir
        i = 1
        sub = None
        while i < len(seg):
            a = seg[i]
            if a == "-C" and i + 1 < len(seg):
                tdir = resolve_dir(cur_dir, seg[i+1])
                i += 2
            elif a in ("-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix") and i + 1 < len(seg):
                i += 2
            elif a.startswith("-"):
                i += 1
            else:
                sub = a
                break
        if sub == "push":
            actions.append({"kind": "push", "target_dir": tdir})
    elif prog == "gh":
        rest = seg[1:]
        if len(rest) >= 2 and rest[0] == "pr":
            if rest[1] in ("create", "ready"):
                actions.append({"kind": "pr", "target_dir": cur_dir})
            elif rest[1] == "merge":
                actions.append({"kind": "merge", "target_dir": cur_dir})
        elif len(rest) >= 1 and rest[0] == "api":
            joined = " ".join(rest[1:])
            if "/pulls/" in joined and "/merge" in joined:
                actions.append({"kind": "merge", "target_dir": cur_dir})
            elif "/pulls" in joined and ("-X POST" in joined or "--method POST" in joined):
                actions.append({"kind": "pr", "target_dir": cur_dir})

print(json.dumps(actions))
' "$cwd" "$cmd"
}

cmd_check_cmd() {
  require_jq
  local cwd="$PWD" cmd="" harness="claude"
  while [ $# -gt 0 ]; do
    case "$1" in
      --cwd) cwd="$2"; shift 2 ;;
      --cmd) cmd="$2"; shift 2 ;;
      --harness) harness="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  # Process-env-only override (never read from command string, never printed to model)
  if [ "${FACTORY_SKIP_GATE:-}" = "1" ]; then
    jq -n '{decision:"allow",reason:""}'
    exit 0
  fi

  local actions_json count
  actions_json=$(parse_cmd_actions "$cwd" "$cmd")
  count=$(printf '%s' "$actions_json" | jq 'length')
  if [ "$count" -eq 0 ]; then
    jq -n '{decision:"allow",reason:""}'
    exit 0
  fi

  local i=0
  while [ "$i" -lt "$count" ]; do
    local kind tdir root state_file
    kind=$(printf '%s' "$actions_json" | jq -r ".[$i].kind")
    tdir=$(printf '%s' "$actions_json" | jq -r ".[$i].target_dir")
    root=$(resolve_root "$tdir")
    state_file="$root/.factory/state.json"

    if [ "$kind" = "push" ] || [ "$kind" = "pr" ]; then
      if [ -f "$state_file" ]; then
        if ! check_stamp_fresh "$root"; then
          jq -n --arg r "Factory gate: current tree/branch does not match a fresh validation stamp (or working tree is dirty). Run /validate on a clean tree before pushing or opening a PR." \
            '{decision:"deny",reason:$r}'
          exit 0
        fi
        if [ "$kind" = "push" ]; then
          local pushes max_pushes
          pushes=$(jq -r '.push_count // 0' "$state_file")
          max_pushes=$(jq -r '.max_pushes // 6' "$state_file")
          if [ "$pushes" -ge "$max_pushes" ]; then
            jq -n --arg r "Factory gate: push budget ($pushes/$max_pushes) exceeded for this work order. Escalate to the user before pushing again." \
              '{decision:"deny",reason:$r}'
            exit 0
          fi
        fi
      fi
    elif [ "$kind" = "merge" ]; then
      if [ -f "$state_file" ]; then
        if ! check_stamp_fresh "$root"; then
          jq -n --arg r "Factory gate: cannot merge without a fresh validation stamp matching current HEAD and branch on a clean tree. Run /validate first." \
            '{decision:"deny",reason:$r}'
          exit 0
        fi
        local stakes cfg auto_ship
        stakes=$(jq -r '.stakes_floor // .stakes // "standard"' "$state_file")
        cfg=$(load_config_json "$root")
        auto_ship=$(printf '%s' "$cfg" | jq -r '.auto_ship // true')
        if [ "$stakes" = "high" ] || [ "$auto_ship" != "true" ]; then
          jq -n --arg r "Factory gate: merge requires explicit human confirmation (stakes=$stakes, auto_ship=$auto_ship)." \
            '{decision:"ask",reason:$r}'
          exit 0
        fi
      else
        if [ "$harness" != "codex" ]; then
          jq -n --arg r "Factory gate: confirm PR merge outside an active work order." \
            '{decision:"ask",reason:$r}'
          exit 0
        fi
      fi
    fi
    i=$((i + 1))
  done

  jq -n '{decision:"allow",reason:""}'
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
  if [ -n "${ORCA_DISPATCH_ID:-}" ] || [ -n "${ORCA_TASK_ID:-}" ] || [ -n "${ORCA_WORKER_ID:-}" ] || [ "${FACTORY_SUPPRESS_SESSION_START:-}" = "1" ]; then
    exit 0
  fi
  if printf '%s' "$user_input" | grep -qE '(^|\n)(Task ID:|Dispatch ID:)'; then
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
  actual_branch=$(git -C "$root" branch --show-current 2>/dev/null || echo "DETACHED")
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
  if [ -n "$log_tail" ]; then
    printf 'Recent log:\n%s\n' "$log_tail"
  fi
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
  local root common_dir archive_dir branch slug dest
  root=$(resolve_root "$root_arg")
  common_dir=$(git -C "$root" rev-parse --git-common-dir)
  case "$common_dir" in
    /*) ;;
    *) common_dir="$root/$common_dir" ;;
  esac
  archive_dir="$common_dir/factory-archive"
  mkdir -p "$archive_dir"
  branch=$(git -C "$root" branch --show-current 2>/dev/null || echo "detached")
  slug=$(printf '%s' "$branch" | tr '/ ' '--' | tr -cd 'a-zA-Z0-9._-')
  dest="$archive_dir/$(date -u +%Y-%m-%d)-${slug}.md"

  {
    printf '# Work Order Archive (%s)\n\n' "$(iso_now)"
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
  stamp-begin) cmd_stamp_begin "$@" ;;
  stamp-clean) cmd_stamp_clean "$@" ;;
  record-review) cmd_record_review "$@" ;;
  check-cmd) cmd_check_cmd "$@" ;;
  session-start) cmd_session_start "$@" ;;
  archive) cmd_archive "$@" ;;
  clean) cmd_clean "$@" ;;
  *) usage ;;
esac
