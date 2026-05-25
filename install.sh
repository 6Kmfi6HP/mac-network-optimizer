#!/usr/bin/env bash

set -eu

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_NAME="network-optimizer-skill"
SRC="${ROOT}/skills/${SKILL_NAME}"
TARGET="${1:-}"

usage() {
  cat <<'USAGE'
Usage: ./install.sh <target>

Targets:
  codex-user    Copy the skill to ~/.agents/skills/network-optimizer-skill
  claude-user   Copy the skill to ~/.claude/skills/network-optimizer-skill
  agents-user   Alias for codex-user; uses the common Agent Skills user location

For plugin installation, prefer the marketplace instructions in README.md.
USAGE
}

copy_skill() {
  dest="$1"
  parent="$(dirname "$dest")"
  stamp="$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$parent"
  if [ -e "$dest" ]; then
    backup="${dest}.bak-${stamp}"
    mv "$dest" "$backup"
    echo "Existing skill moved to: $backup"
  fi
  cp -R "$SRC" "$dest"
  echo "Installed skill to: $dest"
}

case "$TARGET" in
  codex-user|agents-user)
    copy_skill "${HOME}/.agents/skills/${SKILL_NAME}"
    ;;
  claude-user)
    copy_skill "${HOME}/.claude/skills/${SKILL_NAME}"
    ;;
  -h|--help|"")
    usage
    ;;
  *)
    echo "Unknown target: $TARGET" >&2
    usage >&2
    exit 2
    ;;
esac
