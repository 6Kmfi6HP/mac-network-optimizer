#!/usr/bin/env bash

set -u

PHASE="${1:-before}"
BASE_DIR="${2:-.}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${BASE_DIR%/}/network-audit-${PHASE}-${STAMP}"
MAX_BYTES="${MAX_BYTES:-20000}"
DOMAIN="${DOMAIN:-www.apple.com}"
PUBLIC_DNS="${PUBLIC_DNS:-1.1.1.1 8.8.8.8}"

have() {
  command -v "$1" >/dev/null 2>&1
}

capture() {
  local file="$1"
  shift
  {
    printf '# command:'
    printf ' %q' "$@"
    printf '\n# captured_at: %s\n\n' "$(date -Is)"
    "$@" 2>&1 | head -c "$MAX_BYTES"
    local status="${PIPESTATUS[0]}"
    printf '\n\n# exit_status: %s\n' "$status"
  } >"${OUT_DIR}/${file}"
}

capture_sh() {
  local file="$1"
  shift
  {
    printf '# command: %s\n# captured_at: %s\n\n' "$*" "$(date -Is)"
    /bin/bash -lc "$*" 2>&1 | head -c "$MAX_BYTES"
    local status="${PIPESTATUS[0]}"
    printf '\n\n# exit_status: %s\n' "$status"
  } >"${OUT_DIR}/${file}"
}

safe_name() {
  printf '%s' "$1" | tr -c '[:alnum:]._' '-'
}

summary_common() {
  local os_name="$1"
  local default_iface="$2"
  local router="$3"
  {
    echo "# Network Audit: ${PHASE}"
    echo
    echo "- OS: ${os_name}"
    echo "- Output directory: ${OUT_DIR}"
    echo "- Captured at: $(date -Is)"
    echo "- Default interface: ${default_iface:-unknown}"
    echo "- Default router: ${router:-unknown}"
    echo "- DNS test domain: ${DOMAIN}"
    echo "- Public DNS ping targets: ${PUBLIC_DNS}"
    echo
    echo "## Next Step"
    echo
    echo "Run the matching after audit after approved changes, then compare with:"
    echo
    echo '```bash'
    echo "python3 skills/network-optimizer-skill/scripts/compare-network-runs.py BEFORE_DIR AFTER_DIR"
    echo '```'
  } >"${OUT_DIR}/SUMMARY.md"
}

dns_tests() {
  local resolvers="$1"
  if [[ -z "${resolvers// }" ]]; then
    resolvers="$PUBLIC_DNS"
  fi
  if have dig; then
    for resolver in $resolvers $PUBLIC_DNS; do
      capture "dns/$(safe_name "$resolver").txt" dig "@${resolver}" "$DOMAIN" A +time=2 +tries=1 +stats +noall +answer
    done
  elif have drill; then
    for resolver in $resolvers $PUBLIC_DNS; do
      capture "dns/$(safe_name "$resolver").txt" drill "@${resolver}" "$DOMAIN"
    done
  else
    echo "dig/drill not found; DNS timing unavailable" >"${OUT_DIR}/dns/unavailable.txt"
  fi
}

ping_targets() {
  local router="$1"
  if [[ -n "$router" ]]; then
    capture "ping/router-$(safe_name "$router").txt" ping -c 20 -i 0.2 "$router"
  else
    echo "No default gateway found" >"${OUT_DIR}/ping/router.txt"
  fi
  for host in $PUBLIC_DNS; do
    capture "ping/public-$(safe_name "$host").txt" ping -c 20 -i 0.2 "$host"
  done
}

audit_macos() {
  local airport="/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport"
  local default_route router default_iface resolvers

  default_route="$(route -n get default 2>/dev/null || true)"
  router="$(printf '%s\n' "$default_route" | awk '/gateway:/{print $2; exit}')"
  default_iface="$(printf '%s\n' "$default_route" | awk '/interface:/{print $2; exit}')"
  resolvers="$(scutil --dns 2>/dev/null | awk '/nameserver\[[0-9]+\]/{print $3}' | sort -u | tr '\n' ' ')"

  capture system.txt sw_vers
  capture uname.txt uname -a
  capture default-route.txt route -n get default
  capture nwi.txt scutil --nwi
  capture proxy.txt scutil --proxy
  capture dns.txt scutil --dns
  capture service-order.txt networksetup -listnetworkserviceorder
  capture hardware-ports.txt networksetup -listallhardwareports
  capture ifconfig.txt ifconfig
  capture_sh tunnel-interfaces.txt "ifconfig | grep -E '^(utun|ppp|tap|tun|wg|bridge)' -A 4 || true"
  capture_sh route-table.txt "netstat -rn | head -c ${MAX_BYTES}"

  if have networkQuality; then
    capture networkquality.txt networkQuality -v
  else
    echo "networkQuality not found" >"${OUT_DIR}/networkquality.txt"
  fi

  if [[ -x "$airport" ]]; then
    capture wifi-info.txt "$airport" -I
    capture wifi-scan.txt "$airport" -s
  else
    echo "airport tool not found at $airport" >"${OUT_DIR}/wifi-info.txt"
  fi

  if [[ -n "$default_iface" ]]; then
    capture_sh "mtu-${default_iface}.txt" "ifconfig ${default_iface} | head -c ${MAX_BYTES}"
  fi

  ping_targets "$router"
  dns_tests "$resolvers"

  capture_sh background-network-processes.txt "ps aux | grep -Ei 'vpn|tailscale|wireguard|openvpn|shadowrocket|stash|clash|surge|sing-box|xray|v2ray|icloud|dropbox|onedrive|baidu|aria2|qbittorrent|transmission|download|utun' | grep -v grep || true"
  if have nettop; then
    capture_sh nettop.txt "nettop -P -L 1 -x 2>/dev/null | head -c ${MAX_BYTES}"
  else
    echo "nettop not found" >"${OUT_DIR}/nettop.txt"
  fi

  summary_common "macOS" "$default_iface" "$router"
}

audit_linux() {
  local default_route router default_iface resolvers

  default_route="$(ip route show default 2>/dev/null | head -n 1 || true)"
  router="$(printf '%s\n' "$default_route" | awk '{for (i=1;i<=NF;i++) if ($i=="via") {print $(i+1); exit}}')"
  default_iface="$(printf '%s\n' "$default_route" | awk '{for (i=1;i<=NF;i++) if ($i=="dev") {print $(i+1); exit}}')"
  resolvers="$(awk '/^nameserver /{print $2}' /etc/resolv.conf 2>/dev/null | sort -u | tr '\n' ' ')"

  capture uname.txt uname -a
  capture_sh os-release.txt "cat /etc/os-release 2>/dev/null || true"
  capture_sh ip-brief.txt "ip -br addr 2>/dev/null || true"
  capture_sh default-route.txt "ip route show default 2>/dev/null || true"
  capture_sh route-to-public.txt "ip route get 1.1.1.1 2>/dev/null || true"
  capture_sh link-details.txt "ip -s link 2>/dev/null || true"
  capture_sh addresses.txt "ip addr show 2>/dev/null || true"
  capture_sh resolv-conf.txt "cat /etc/resolv.conf 2>/dev/null || true"
  capture_sh sysctl-tcp-qdisc.txt "sysctl net.ipv4.tcp_available_congestion_control net.ipv4.tcp_congestion_control net.core.default_qdisc 2>/dev/null || true"
  capture_sh qdisc.txt "tc qdisc show 2>/dev/null || true"
  capture_sh sockets.txt "ss -tuna 2>/dev/null | head -c ${MAX_BYTES}"
  capture_sh tunnel-interfaces.txt "ip -br link 2>/dev/null | grep -Ei 'tun|tap|wg|tailscale|zt|ppp|vpn|docker|br-' || true"

  if have resolvectl; then
    capture resolvectl.txt resolvectl status
  fi
  if have nmcli; then
    capture nmcli-device-status.txt nmcli device status
    capture_sh nmcli-device-show.txt "nmcli -f GENERAL,IP4,IP6 device show 2>/dev/null | head -c ${MAX_BYTES}"
    capture_sh nmcli-wifi.txt "nmcli -f IN-USE,SSID,BSSID,CHAN,RATE,SIGNAL,BARS,SECURITY dev wifi list 2>/dev/null | head -c ${MAX_BYTES}"
  fi
  if have iw; then
    capture iw-dev.txt iw dev
    if [[ -n "$default_iface" ]]; then
      capture_sh "wifi-link-${default_iface}.txt" "iw dev ${default_iface} link 2>/dev/null || true"
    fi
  fi
  if have ethtool && [[ -n "$default_iface" ]]; then
    capture_sh "ethtool-${default_iface}.txt" "ethtool ${default_iface} 2>/dev/null || true"
    capture_sh "ethtool-stats-${default_iface}.txt" "ethtool -S ${default_iface} 2>/dev/null | head -c ${MAX_BYTES}"
  fi

  ping_targets "$router"
  dns_tests "$resolvers"

  capture_sh background-network-processes.txt "ps aux | grep -Ei 'vpn|tailscale|wireguard|openvpn|shadowrocket|stash|clash|surge|sing-box|xray|v2ray|icloud|dropbox|onedrive|baidu|aria2|qbittorrent|transmission|download|utun|tun2socks' | grep -v grep || true"
  summary_common "Linux" "$default_iface" "$router"
  {
    echo
    echo "## Linux BBR/FQ"
    echo
    echo "For BBR/FQ analysis:"
    echo
    echo '```bash'
    echo "skills/network-optimizer-skill/scripts/linux-bbr-fq.sh diagnose"
    echo '```'
  } >>"${OUT_DIR}/SUMMARY.md"
}

mkdir -p "$OUT_DIR/dns" "$OUT_DIR/ping"

case "$(uname -s 2>/dev/null || echo unknown)" in
  Darwin)
    audit_macos
    ;;
  Linux)
    audit_linux
    ;;
  *)
    {
      echo "# Network Audit"
      echo
      echo "This shell script supports macOS and Linux."
      echo "For Windows, use scripts/windows-network-audit.ps1."
      echo
      uname -a 2>&1 || true
    } >"${OUT_DIR}/SUMMARY.md"
    echo "$OUT_DIR"
    exit 2
    ;;
esac

echo "$OUT_DIR"
