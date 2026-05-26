#!/usr/bin/env bash

set -euo pipefail

ACTION="${1:-diagnose}"
MODE="${2:-}"
CONFIG_FILE="/etc/sysctl.d/90-network-optimizer-bbr.conf"
BACKUP_DIR="/var/tmp"

EXTENDED_SYSCTLS=(
  "net.ipv4.tcp_fastopen=3"
  "net.ipv4.tcp_mtu_probing=1"
  "net.ipv4.tcp_slow_start_after_idle=0"
  "net.ipv4.tcp_no_metrics_save=1"
  "net.core.rmem_max=16777216"
  "net.core.wmem_max=16777216"
  "net.ipv4.tcp_rmem=4096 131072 16777216"
  "net.ipv4.tcp_wmem=4096 16384 16777216"
  "net.core.netdev_max_backlog=5000"
  "net.core.somaxconn=4096"
)

die() {
  echo "error: $*" >&2
  exit 1
}

timestamp_iso() {
  date -Is 2>/dev/null || date -u +"%Y-%m-%dT%H:%M:%SZ"
}

is_linux() {
  [[ "$(uname -s 2>/dev/null)" == "Linux" ]]
}

get_sysctl() {
  local key="$1"
  local value proc_path
  if command -v sysctl >/dev/null 2>&1; then
    value="$(sysctl -n "$key" 2>/dev/null || true)"
  else
    proc_path="/proc/sys/${key//./\/}"
    if [[ -r "$proc_path" ]]; then
      value="$(<"$proc_path")"
    else
      value=""
    fi
  fi
  if [[ -n "$value" ]]; then
    echo "$value"
  else
    echo "unavailable"
  fi
}

set_sysctl_value() {
  local key="$1"
  local value="$2"
  local proc_path
  if command -v sysctl >/dev/null 2>&1; then
    sysctl -w "${key}=${value}"
  else
    proc_path="/proc/sys/${key//./\/}"
    [[ -w "$proc_path" ]] || die "sysctl command not found and ${proc_path} is not writable."
    printf '%s\n' "$value" >"$proc_path"
    echo "${key} = ${value}"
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

kernel_major_minor() {
  local kernel major minor
  kernel="$(uname -r)"
  major="${kernel%%.*}"
  minor="${kernel#*.}"
  minor="${minor%%.*}"
  [[ "$major" =~ ^[0-9]+$ ]] || major=0
  [[ "$minor" =~ ^[0-9]+$ ]] || minor=0
  echo "${major} ${minor}"
}

detect_bbr_generation_hint() {
  local major minor
  read -r major minor < <(kernel_major_minor)
  if ! has_bbr; then
    echo "unavailable (bbr is not listed by net.ipv4.tcp_available_congestion_control)"
  elif [[ "$major" -lt 4 || ( "$major" -eq 4 && "$minor" -lt 9 ) ]]; then
    echo "unexpected listing on kernel <4.9; verify vendor backports before applying"
  else
    echo "kernel exposes 'bbr'. Do not infer BBRv3 from kernel version alone; verify the vendor kernel or BBR source branch if BBRv3 specifically matters."
  fi
}

has_bbr() {
  available_cc | tr ' ' '\n' | grep -qx bbr
}

require_sysctl_available() {
  local mode="$1"
  local cc qdisc
  cc="$(current_cc)"
  qdisc="$(current_qdisc)"
  [[ "$cc" != "unavailable" ]] || die "net.ipv4.tcp_congestion_control is unavailable in this environment."
  if [[ "$mode" != "bbr" ]]; then
    [[ "$qdisc" != "unavailable" ]] || die "net.core.default_qdisc is unavailable in this environment."
  fi
}

require_linux() {
  is_linux || die "BBR/FQ tuning is Linux-only."
}

require_root() {
  [[ "${EUID:-$(id -u)}" -eq 0 ]] || die "apply/restore requires root. Re-run with sudo after user approval."
}

detect_container() {
  if [[ -f /.dockerenv ]]; then
    echo "Docker container"
  elif [[ -f /run/.containerenv ]]; then
    echo "Podman container"
  elif [[ -r /proc/1/environ ]] && tr '\0' '\n' </proc/1/environ 2>/dev/null | grep -q '^container='; then
    echo "Container (systemd)"
  elif grep -qsF "kubepods" /proc/1/cgroup 2>/dev/null; then
    echo "Kubernetes pod"
  else
    echo "bare-metal/VM"
  fi
}

print_container_warning() {
  local env_type
  env_type="$(detect_container)"
  echo "Environment: ${env_type}"
  if [[ "$env_type" != "bare-metal/VM" ]]; then
    echo "WARNING: Some net.core.* sysctls may be node-level or blocked from this environment."
    echo "Namespaced net.ipv4.tcp_* sysctls may still depend on container security policy."
  fi
}

print_diagnose() {
  require_linux
  echo "# Linux BBR/FQ diagnosis"
  echo
  echo "Kernel: $(uname -r)"
  echo "BBR implementation hint: $(detect_bbr_generation_hint)"
  echo "Available congestion controls: $(available_cc)"
  echo "Current congestion control: $(current_cc)"
  echo "Default qdisc: $(current_qdisc)"
  print_container_warning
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
    bbr|bbr-fq|extended) ;;
    *) die "mode must be 'bbr', 'bbr-fq', or 'extended'" ;;
  esac
}

planned_pairs() {
  local mode="$1"
  validate_mode "$mode"
  if [[ "$mode" == "bbr-fq" || "$mode" == "extended" ]]; then
    echo "net.core.default_qdisc=fq"
  fi
  echo "net.ipv4.tcp_congestion_control=bbr"
  if [[ "$mode" == "extended" ]]; then
    printf '%s\n' "${EXTENDED_SYSCTLS[@]}"
  fi
}

planned_config() {
  planned_pairs "$1"
}

planned_config_for_apply() {
  local mode="$1"
  local pair key
  planned_pairs "$mode" | while IFS= read -r pair; do
    key="${pair%%=*}"
    if [[ "$(get_sysctl "$key")" != "unavailable" ]]; then
      echo "$pair"
    else
      echo "# skipped unavailable sysctl: $pair"
    fi
  done
}

planned_keys() {
  planned_pairs "$1" | awk -F= '!seen[$1]++ {print $1}'
}

print_plan() {
  local mode="${1:-bbr-fq}"
  require_linux
  validate_mode "$mode"
  echo "# Planned Linux network optimization: ${mode}"
  echo
  print_container_warning
  echo
  echo "Current values:"
  planned_keys "$mode" | while read -r key; do
    echo "- ${key}=$(get_sysctl "$key")"
  done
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
  if [[ "$mode" == "extended" ]]; then
    echo
    echo "Extended mode is an advanced server-workload tuning profile. Review each sysctl and approve it separately from basic BBR/FQ."
  fi
  echo "Rollback will use the backup file printed by apply mode."
}

write_backup() {
  local mode="$1"
  local stamp backup key value
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="${BACKUP_DIR}/network-optimizer-skill-bbr-backup-${stamp}.env"
  {
    echo "FORMAT_VERSION='2'"
    echo "PREVIOUS_CC='$(current_cc)'"
    echo "PREVIOUS_QDISC='$(current_qdisc)'"
    echo "CONFIG_FILE='${CONFIG_FILE}'"
    echo "CREATED_AT='$(timestamp_iso)'"
    planned_keys "$mode" | while read -r key; do
      value="$(get_sysctl "$key")"
      echo "SYSCTL ${key}=${value}"
    done
  } >"$backup"
  echo "$backup"
}

verify_apply() {
  local mode="$1"
  local pair key expected actual failures=0
  echo
  echo "=== Post-apply verification ==="
  while IFS= read -r pair; do
    key="${pair%%=*}"
    expected="${pair#*=}"
    actual="$(get_sysctl "$key")"
    if [[ "$actual" == "unavailable" ]]; then
      echo "SKIP ${key}: unavailable in this environment"
    elif [[ "$actual" == "$expected" ]]; then
      echo "OK ${key}: ${actual}"
    else
      echo "WARN ${key}: ${actual} (expected: ${expected})"
      failures=$((failures + 1))
    fi
  done < <(planned_pairs "$mode")
  if [[ "$failures" -gt 0 ]]; then
    echo "WARNING: One or more settings did not take effect. Check container policy, provider policy, or kernel support."
  fi
}

apply_mode() {
  local mode="${1:-}"
  require_linux
  require_root
  validate_mode "$mode"
  print_container_warning
  echo

  if ! has_bbr; then
    echo "BBR is not currently listed; trying to load tcp_bbr with modprobe."
    modprobe tcp_bbr 2>/dev/null || true
  fi
  has_bbr || die "bbr is still not available. Kernel may be too old or built without CONFIG_TCP_CONG_BBR."
  require_sysctl_available "$mode"

  local backup
  backup="$(write_backup "$mode")"
  planned_config_for_apply "$mode" >"$CONFIG_FILE"

  if command -v sysctl >/dev/null 2>&1; then
    sysctl -p "$CONFIG_FILE"
  else
    while IFS= read -r pair; do
      [[ -n "$pair" && "$pair" != \#* ]] || continue
      set_sysctl_value "${pair%%=*}" "${pair#*=}"
    done <"$CONFIG_FILE"
  fi

  echo
  echo "Applied mode: ${mode}"
  echo "Backup file: ${backup}"
  echo "Managed config: ${CONFIG_FILE}"
  echo
  verify_apply "$mode"
  echo
  print_diagnose
  echo
  echo "Note: net.core.default_qdisc affects default qdisc creation. It may not replace every live interface qdisc immediately."
}

backup_var() {
  local name="$1"
  local file="$2"
  awk -F= -v key="$name" '
    $1 == key {
      value = substr($0, length(key) + 2)
      gsub(/^'\''|'\''$/, "", value)
      print value
      exit
    }
  ' "$file"
}

restore_backup() {
  local backup="${1:-}"
  require_linux
  require_root
  [[ -n "$backup" ]] || die "restore requires a backup file path"
  [[ -f "$backup" ]] || die "backup file not found: $backup"

  if grep -q '^SYSCTL ' "$backup"; then
    while IFS= read -r line; do
      [[ "$line" == SYSCTL\ * ]] || continue
      local rest key value
      rest="${line#SYSCTL }"
      key="${rest%%=*}"
      value="${rest#*=}"
      if [[ "$value" != "unavailable" ]]; then
        set_sysctl_value "$key" "$value"
      else
        echo "Skipping unavailable backup value for ${key}"
      fi
    done <"$backup"
  else
    local previous_cc previous_qdisc
    previous_cc="$(backup_var PREVIOUS_CC "$backup")"
    previous_qdisc="$(backup_var PREVIOUS_QDISC "$backup")"
    [[ -n "$previous_cc" ]] || die "backup missing PREVIOUS_CC"
    [[ -n "$previous_qdisc" ]] || die "backup missing PREVIOUS_QDISC"
    set_sysctl_value "net.ipv4.tcp_congestion_control" "$previous_cc"
    set_sysctl_value "net.core.default_qdisc" "$previous_qdisc"
  fi

  if [[ -f "$CONFIG_FILE" ]]; then
    mv "$CONFIG_FILE" "${CONFIG_FILE}.disabled-$(date +%Y%m%d-%H%M%S)"
  fi

  echo "Restored live sysctl values from: $backup"
  print_diagnose
}

usage() {
  cat <<'USAGE'
Usage:
  linux-bbr-fq.sh diagnose
  linux-bbr-fq.sh plan bbr
  linux-bbr-fq.sh plan bbr-fq
  linux-bbr-fq.sh plan extended
  sudo linux-bbr-fq.sh apply bbr
  sudo linux-bbr-fq.sh apply bbr-fq
  sudo linux-bbr-fq.sh apply extended
  sudo linux-bbr-fq.sh restore /var/tmp/network-optimizer-skill-bbr-backup-YYYYmmdd-HHMMSS.env

Notes:
  bbr      sets net.ipv4.tcp_congestion_control=bbr
  bbr-fq   sets net.core.default_qdisc=fq and net.ipv4.tcp_congestion_control=bbr
  extended adds conservative server TCP buffer, PMTU probing, backlog, and Fast Open sysctls.
           Treat this as an advanced operation requiring separate user approval.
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
