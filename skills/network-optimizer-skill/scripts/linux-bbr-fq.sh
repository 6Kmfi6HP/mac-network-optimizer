#!/usr/bin/env bash

set -eu

ACTION="${1:-diagnose}"
MODE="${2:-}"
CONFIG_FILE="/etc/sysctl.d/90-network-optimizer-bbr.conf"
BACKUP_DIR="/var/tmp"

die() {
  echo "error: $*" >&2
  exit 1
}

is_linux() {
  [[ "$(uname -s 2>/dev/null)" == "Linux" ]]
}

get_sysctl() {
  local value
  value="$(sysctl -n "$1" 2>/dev/null || true)"
  if [[ -n "$value" ]]; then
    echo "$value"
  else
    echo "unavailable"
  fi
}

available_cc() {
  get_sysctl net.ipv4.tcp_available_congestion_control
}

current_cc() {
  get_sysctl net.ipv4.tcp_congestion_control
}

current_qdisc() {
  get_sysctl net.core.default_qdisc
}

has_bbr() {
  available_cc | tr ' ' '\n' | grep -qx bbr
}

require_sysctl_available() {
  local cc qdisc
  cc="$(current_cc)"
  qdisc="$(current_qdisc)"
  [[ "$cc" != "unavailable" ]] || die "net.ipv4.tcp_congestion_control is unavailable in this environment."
  [[ "$qdisc" != "unavailable" ]] || die "net.core.default_qdisc is unavailable in this environment."
}

require_linux() {
  is_linux || die "BBR/FQ tuning is Linux-only."
}

require_root() {
  [[ "${EUID:-$(id -u)}" -eq 0 ]] || die "apply/restore requires root. Re-run with sudo after user approval."
}

print_diagnose() {
  require_linux
  echo "# Linux BBR/FQ diagnosis"
  echo
  echo "Kernel: $(uname -r)"
  echo "Available congestion controls: $(available_cc)"
  echo "Current congestion control: $(current_cc)"
  echo "Default qdisc: $(current_qdisc)"
  echo
  echo "tcp_bbr module:"
  if command -v lsmod >/dev/null 2>&1; then
    lsmod | grep '^tcp_bbr' || echo "tcp_bbr not shown by lsmod"
  else
    echo "lsmod not available"
  fi
  echo
  echo "qdisc state:"
  if command -v tc >/dev/null 2>&1; then
    tc qdisc show 2>/dev/null | head -c 12000 || true
    echo
  else
    echo "tc not available"
  fi
  echo
  if has_bbr; then
    echo "BBR status: available"
  else
    echo "BBR status: not currently listed. In apply mode, the script can try: modprobe tcp_bbr"
  fi
}

validate_mode() {
  case "$1" in
    bbr|bbr-fq) ;;
    *) die "mode must be 'bbr' or 'bbr-fq'" ;;
  esac
}

planned_config() {
  local mode="$1"
  validate_mode "$mode"
  if [[ "$mode" == "bbr-fq" ]]; then
    echo "net.core.default_qdisc=fq"
  fi
  echo "net.ipv4.tcp_congestion_control=bbr"
}

print_plan() {
  local mode="${1:-bbr-fq}"
  require_linux
  validate_mode "$mode"
  echo "# Planned Linux network optimization: ${mode}"
  echo
  echo "Current values:"
  echo "- net.ipv4.tcp_congestion_control=$(current_cc)"
  echo "- net.core.default_qdisc=$(current_qdisc)"
  echo
  echo "Managed sysctl file:"
  echo "- ${CONFIG_FILE}"
  echo
  echo "Content:"
  echo '```text'
  planned_config "$mode"
  echo '```'
  echo
  echo "Apply command after user approval:"
  echo '```bash'
  echo "sudo skills/network-optimizer-skill/scripts/linux-bbr-fq.sh apply ${mode}"
  echo '```'
  echo
  echo "Rollback will use the backup file printed by apply mode."
}

write_backup() {
  local stamp backup
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="${BACKUP_DIR}/network-optimizer-skill-bbr-backup-${stamp}.env"
  {
    echo "PREVIOUS_CC='$(current_cc)'"
    echo "PREVIOUS_QDISC='$(current_qdisc)'"
    echo "CONFIG_FILE='${CONFIG_FILE}'"
    echo "CREATED_AT='$(date -Is)'"
  } >"$backup"
  echo "$backup"
}

apply_mode() {
  local mode="${1:-}"
  require_linux
  require_root
  validate_mode "$mode"

  if ! has_bbr; then
    echo "BBR is not currently listed; trying to load tcp_bbr with modprobe."
    modprobe tcp_bbr 2>/dev/null || true
  fi
  has_bbr || die "bbr is still not available. Kernel may be too old or built without CONFIG_TCP_CONG_BBR."
  require_sysctl_available

  local backup
  backup="$(write_backup)"
  planned_config "$mode" >"$CONFIG_FILE"

  if command -v sysctl >/dev/null 2>&1; then
    sysctl -p "$CONFIG_FILE"
  else
    die "sysctl command not found."
  fi

  echo
  echo "Applied mode: ${mode}"
  echo "Backup file: ${backup}"
  echo "Managed config: ${CONFIG_FILE}"
  echo
  print_diagnose
  echo
  echo "Note: net.core.default_qdisc affects default qdisc creation. It may not replace every live interface qdisc immediately."
}

restore_backup() {
  local backup="${1:-}"
  require_linux
  require_root
  [[ -n "$backup" ]] || die "restore requires a backup file path"
  [[ -f "$backup" ]] || die "backup file not found: $backup"

  # shellcheck disable=SC1090
  . "$backup"
  [[ -n "${PREVIOUS_CC:-}" ]] || die "backup missing PREVIOUS_CC"
  [[ -n "${PREVIOUS_QDISC:-}" ]] || die "backup missing PREVIOUS_QDISC"

  sysctl -w "net.ipv4.tcp_congestion_control=${PREVIOUS_CC}"
  sysctl -w "net.core.default_qdisc=${PREVIOUS_QDISC}"

  if [[ -f "$CONFIG_FILE" ]]; then
    mv "$CONFIG_FILE" "${CONFIG_FILE}.disabled-$(date +%Y%m%d-%H%M%S)"
  fi

  echo "Restored live sysctl values from: $backup"
  echo "Previous congestion control: ${PREVIOUS_CC}"
  echo "Previous default qdisc: ${PREVIOUS_QDISC}"
}

usage() {
  cat <<'USAGE'
Usage:
  linux-bbr-fq.sh diagnose
  linux-bbr-fq.sh plan bbr
  linux-bbr-fq.sh plan bbr-fq
  sudo linux-bbr-fq.sh apply bbr
  sudo linux-bbr-fq.sh apply bbr-fq
  sudo linux-bbr-fq.sh restore /var/tmp/network-optimizer-skill-bbr-backup-YYYYmmdd-HHMMSS.env

Notes:
  bbr    sets net.ipv4.tcp_congestion_control=bbr
  bbr-fq sets net.core.default_qdisc=fq and net.ipv4.tcp_congestion_control=bbr
USAGE
}

case "$ACTION" in
  diagnose)
    print_diagnose
    ;;
  plan)
    print_plan "${MODE:-bbr-fq}"
    ;;
  apply)
    apply_mode "$MODE"
    ;;
  restore)
    restore_backup "$MODE"
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
