#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_NAME="network-optimizer-skill"
SRC="${ROOT}/skills/${SKILL_NAME}"
ACTION="install"
TARGET="${1:-}"

usage() {
  cat <<'USAGE'
Usage:
  ./install.sh <target>
  ./install.sh install <target>
  ./install.sh uninstall <target>

Targets:
  codex-user    Copy the skill to ~/.agents/skills/network-optimizer-skill
  claude-user   Copy the skill to ~/.claude/skills/network-optimizer-skill
  agents-user   Alias for codex-user; uses the common Agent Skills user location

For plugin installation, prefer the marketplace instructions in README.md.
USAGE
}

if [[ "${1:-}" == "install" || "${1:-}" == "uninstall" ]]; then
  ACTION="$1"
  TARGET="${2:-}"
fi

target_path() {
  case "$1" in
    codex-user|agents-user)
      echo "${HOME}/.agents/skills/${SKILL_NAME}"
      ;;
    claude-user)
      echo "${HOME}/.claude/skills/${SKILL_NAME}"
      ;;
    *)
      return 1
      ;;
  esac
}

copy_skill() {
  local dest="$1"
  local parent stamp backup
  parent="$(dirname "$dest")"
  stamp="$(date +%Y%m%d-%H%M%S)"
  [[ -d "$SRC" ]] || {
    echo "Skill source not found: $SRC" >&2
    exit 1
  }
  mkdir -p "$parent"
  if [ -e "$dest" ]; then
    backup="${dest}.bak-${stamp}"
    mv "$dest" "$backup"
    echo "Existing skill moved to: $backup"
  fi
  cp -R "$SRC" "$dest"
  echo "Installed skill to: $dest"
}

remove_skill() {
  local dest="$1"
  if [[ -e "$dest" ]]; then
    rm -rf "$dest"
    echo "Removed skill from: $dest"
  else
    echo "Skill is not installed at: $dest"
  fi
}

case "$TARGET" in
  -h|--help|"")
    usage
    exit 0
    ;;
esac

if ! DEST="$(target_path "$TARGET")"; then
  echo "Unknown target: $TARGET" >&2
  usage >&2
  exit 2
fi

case "$ACTION" in
  install)
    copy_skill "$DEST"
    ;;
  uninstall)
    remove_skill "$DEST"
    ;;
  *)
    echo "Unknown action: $ACTION" >&2
    usage >&2
    exit 2
    ;;
esac
