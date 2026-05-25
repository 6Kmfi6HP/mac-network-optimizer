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

mkdir -p "$OUT_DIR/dns" "$OUT_DIR/ping"

if [[ "$(uname -s 2>/dev/null)" != "Darwin" ]]; then
  {
    echo "# macOS Network Audit"
    echo
    echo "This script targets macOS. Current uname:"
    uname -a 2>&1
  } >"${OUT_DIR}/SUMMARY.md"
  echo "$OUT_DIR"
  exit 2
fi

AIRPORT="/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport"
DEFAULT_ROUTE="$(route -n get default 2>/dev/null || true)"
ROUTER="$(printf '%s\n' "$DEFAULT_ROUTE" | awk '/gateway:/{print $2; exit}')"
DEFAULT_IFACE="$(printf '%s\n' "$DEFAULT_ROUTE" | awk '/interface:/{print $2; exit}')"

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

if [[ -x "$AIRPORT" ]]; then
  capture wifi-info.txt "$AIRPORT" -I
  capture wifi-scan.txt "$AIRPORT" -s
else
  echo "airport tool not found at $AIRPORT" >"${OUT_DIR}/wifi-info.txt"
fi

if [[ -n "$DEFAULT_IFACE" ]]; then
  capture_sh "mtu-${DEFAULT_IFACE}.txt" "ifconfig ${DEFAULT_IFACE} | head -c ${MAX_BYTES}"
fi

if [[ -n "$ROUTER" ]]; then
  capture "ping/router-${ROUTER}.txt" ping -c 20 -i 0.2 "$ROUTER"
else
  echo "No default gateway found" >"${OUT_DIR}/ping/router.txt"
fi

for host in $PUBLIC_DNS; do
  capture "ping/public-$(safe_name "$host").txt" ping -c 20 -i 0.2 "$host"
done

RESOLVERS="$(scutil --dns 2>/dev/null | awk '/nameserver\[[0-9]+\]/{print $3}' | sort -u | tr '\n' ' ')"
if [[ -z "${RESOLVERS// }" ]]; then
  RESOLVERS="$PUBLIC_DNS"
fi

if have dig; then
  for resolver in $RESOLVERS $PUBLIC_DNS; do
    capture "dns/$(safe_name "$resolver").txt" dig "@${resolver}" "$DOMAIN" A +time=2 +tries=1 +stats +noall +answer
  done
else
  capture_sh "dns/dscacheutil-${DOMAIN}.txt" "time dscacheutil -q host -a name ${DOMAIN}"
fi

capture_sh background-network-processes.txt "ps aux | grep -Ei 'vpn|tailscale|wireguard|openvpn|shadowrocket|stash|clash|surge|sing-box|xray|v2ray|icloud|dropbox|onedrive|baidu|aria2|qbittorrent|transmission|download|utun' | grep -v grep || true"

if have nettop; then
  capture_sh nettop.txt "nettop -P -L 1 -x 2>/dev/null | head -c ${MAX_BYTES}"
else
  echo "nettop not found" >"${OUT_DIR}/nettop.txt"
fi

{
  echo "# macOS Network Audit: ${PHASE}"
  echo
  echo "- Output directory: ${OUT_DIR}"
  echo "- Captured at: $(date -Is)"
  echo "- Default interface: ${DEFAULT_IFACE:-unknown}"
  echo "- Default router: ${ROUTER:-unknown}"
  echo "- DNS test domain: ${DOMAIN}"
  echo "- Public DNS ping targets: ${PUBLIC_DNS}"
  echo
  echo "## Key Files"
  echo
  echo "- networkquality.txt"
  echo "- dns/"
  echo "- ping/"
  echo "- default-route.txt"
  echo "- nwi.txt"
  echo "- proxy.txt"
  echo "- service-order.txt"
  echo "- wifi-info.txt"
  echo "- wifi-scan.txt"
  echo "- background-network-processes.txt"
  echo "- nettop.txt"
  echo
  echo "## Next Step"
  echo
  echo "Run the matching after audit after approved changes, then compare with:"
  echo
  echo '```bash'
  echo "python3 skills/mac-network-optimizer/scripts/compare-network-runs.py BEFORE_DIR AFTER_DIR"
  echo '```'
} >"${OUT_DIR}/SUMMARY.md"

echo "$OUT_DIR"
