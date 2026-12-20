#!/bin/bash
# Symlink global/AGENTS.md to Claude Code, Antigravity, and Codex global rule locations.
# Backs up any existing non-symlink file before linking. Safe to re-run.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)/AGENTS.md"

link_target() {
  local dest="$1"
  mkdir -p "$(dirname "$dest")"
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$SRC" ]; then
    echo "Up to date: $dest -> $SRC"
    return 0
  fi
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    local backup="${dest}.backup.$(date +%Y%m%d%H%M%S)"
    mv "$dest" "$backup"
    echo "Backed up existing file to $backup"
  fi
  ln -s "$SRC" "$dest"
  echo "Linked $dest -> $SRC"
}

link_target "$HOME/.claude/CLAUDE.md"
link_target "$HOME/.gemini/config/AGENTS.md"
link_target "$HOME/.codex/AGENTS.md"
