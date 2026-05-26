#!/usr/bin/env bash

set -euo pipefail

PHASE="${1:-before}"
BASE_DIR="${2:-.}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${BASE_DIR%/}/network-audit-${PHASE}-${STAMP}"
MAX_BYTES="${MAX_BYTES:-4000}"
COMMAND_TIMEOUT="${COMMAND_TIMEOUT:-15}"
DOMAIN="${DOMAIN:-www.apple.com}"
PUBLIC_DNS="${PUBLIC_DNS:-1.1.1.1 8.8.8.8 9.9.9.9 208.67.222.222}"
IPV6_TARGETS="${IPV6_TARGETS:-2606:4700:4700::1111 2001:4860:4860::8888}"
DNS_BENCH_DOMAINS="${DNS_BENCH_DOMAINS:-example.com google.com github.com}"
DNS_BENCH_RUNS="${DNS_BENCH_RUNS:-3}"
OS_NAME="$(uname -s 2>/dev/null || echo unknown)"
INTERRUPTED=0

cleanup() {
  local status="$1"
  if [[ "$INTERRUPTED" -eq 1 ]]; then
    echo "[!] Audit interrupted. Partial results in: $OUT_DIR" >&2
  fi
  exit "$status"
}

trap 'INTERRUPTED=1; cleanup 130' INT
trap 'INTERRUPTED=1; cleanup 143' TERM

have() {
  command -v "$1" >/dev/null 2>&1
}

timestamp_iso() {
  date -Is 2>/dev/null || date -u +"%Y-%m-%dT%H:%M:%SZ"
}

run_limited() {
  local timeout_sec="$1"
  shift
  local status
  if have timeout; then
    timeout "$timeout_sec" "$@" 2>&1 | head -c "$MAX_BYTES"
    status="${PIPESTATUS[0]}"
  elif have gtimeout; then
    gtimeout "$timeout_sec" "$@" 2>&1 | head -c "$MAX_BYTES"
    status="${PIPESTATUS[0]}"
  else
    "$@" 2>&1 | head -c "$MAX_BYTES"
    status="${PIPESTATUS[0]}"
  fi
  return "$status"
}

run_shell_limited() {
  local timeout_sec="$1"
  shift
  local command="$*"
  local status
  if have timeout; then
    timeout "$timeout_sec" /bin/bash -lc "$command" 2>&1 | head -c "$MAX_BYTES"
    status="${PIPESTATUS[0]}"
  elif have gtimeout; then
    gtimeout "$timeout_sec" /bin/bash -lc "$command" 2>&1 | head -c "$MAX_BYTES"
    status="${PIPESTATUS[0]}"
  else
    /bin/bash -lc "$command" 2>&1 | head -c "$MAX_BYTES"
    status="${PIPESTATUS[0]}"
  fi
  return "$status"
}

capture() {
  local file="$1"
  shift
  mkdir -p "$(dirname "${OUT_DIR}/${file}")"
  {
    printf '# command:'
    printf ' %q' "$@"
    printf '\n# captured_at: %s\n\n' "$(timestamp_iso)"
    set +e
    run_limited "$COMMAND_TIMEOUT" "$@"
    local status="$?"
    set -e
    printf '\n\n# exit_status: %s\n' "$status"
  } >"${OUT_DIR}/${file}"
}

capture_sh() {
  local file="$1"
  shift
  mkdir -p "$(dirname "${OUT_DIR}/${file}")"
  {
    printf '# command: %s\n# captured_at: %s\n\n' "$*" "$(timestamp_iso)"
    set +e
    run_shell_limited "$COMMAND_TIMEOUT" "$*"
    local status="$?"
    set -e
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
    echo "- Captured at: $(timestamp_iso)"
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
      capture "dns/$(safe_name "$resolver").txt" dig "@${resolver}" "$DOMAIN" A +time=2 +tries=1 +noall +answer +stats
    done
  elif have drill; then
    for resolver in $resolvers $PUBLIC_DNS; do
      capture "dns/$(safe_name "$resolver").txt" drill "@${resolver}" "$DOMAIN"
    done
  else
    echo "dig/drill not found; DNS timing unavailable" >"${OUT_DIR}/dns/unavailable.txt"
  fi
}

dns_benchmark() {
  local resolvers="$1"
  local outfile="${OUT_DIR}/dns-benchmark.txt"
  local resolver domain run timing total count status

  if ! have dig; then
    echo "dig not found; DNS benchmark unavailable" >"$outfile"
    return 0
  fi

  if [[ -z "${resolvers// }" ]]; then
    resolvers="$PUBLIC_DNS"
  fi

  {
    echo "=== DNS Resolver Benchmark ==="
    echo "Domains: ${DNS_BENCH_DOMAINS}"
    echo "Runs per domain: ${DNS_BENCH_RUNS}"
    echo
    for resolver in $resolvers $PUBLIC_DNS; do
      total=0
      count=0
      echo "--- Resolver: ${resolver} ---"
      for domain in $DNS_BENCH_DOMAINS; do
        for ((run = 1; run <= DNS_BENCH_RUNS; run++)); do
          set +e
          timing="$(
            run_limited 5 dig "@${resolver}" "$domain" A +time=2 +tries=1 +noall +stats \
              | awk '/Query time:/{print $4; exit}'
          )"
          status="$?"
          set -e
          if [[ "$status" -eq 0 && "$timing" =~ ^[0-9]+$ ]]; then
            echo "  ${domain} (#${run}): ${timing}ms"
            total=$((total + timing))
            count=$((count + 1))
          else
            echo "  ${domain} (#${run}): timeout/unavailable"
          fi
        done
      done
      if [[ "$count" -gt 0 ]]; then
        echo "  Average: $((total / count))ms (${count} queries)"
      else
        echo "  Average: n/a"
      fi
      echo
    done

    echo "--- Current system resolver ---"
    for domain in $DNS_BENCH_DOMAINS; do
      set +e
      timing="$(
        run_limited 5 dig "$domain" A +time=2 +tries=1 +noall +stats \
          | awk '/Query time:/{print $4; exit}'
      )"
      status="$?"
      set -e
      if [[ "$status" -eq 0 && "$timing" =~ ^[0-9]+$ ]]; then
        echo "  ${domain}: ${timing}ms"
      else
        echo "  ${domain}: timeout/unavailable"
      fi
    done
  } | head -c "$MAX_BYTES" >"$outfile"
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

ipv6_tests_linux() {
  capture_sh ipv6-addresses.txt "ip -6 addr show 2>/dev/null || true"
  capture_sh ipv6-default-route.txt "ip -6 route show default 2>/dev/null || true"
  capture_sh ipv6-route-to-cloudflare.txt "ip -6 route get 2606:4700:4700::1111 2>/dev/null || true"
  for host in $IPV6_TARGETS; do
    if have ping6; then
      capture "ping/ipv6-$(safe_name "$host").txt" ping6 -c 5 -W 2 "$host"
    else
      capture "ping/ipv6-$(safe_name "$host").txt" ping -6 -c 5 -W 2 "$host"
    fi
  done
  if have dig; then
    capture ipv6-dns-resolution.txt dig AAAA "$DOMAIN" +time=2 +tries=1 +noall +answer +stats
  else
    echo "dig not found; IPv6 DNS resolution unavailable" >"${OUT_DIR}/ipv6-dns-resolution.txt"
  fi
}

ipv6_tests_macos() {
  capture_sh ipv6-addresses.txt "ifconfig | grep -E 'inet6 ' -B 2 -A 2 || true"
  capture_sh ipv6-default-route.txt "route -n get -inet6 default 2>/dev/null || true"
  capture_sh ipv6-route-table.txt "netstat -rn -f inet6 2>/dev/null | head -c ${MAX_BYTES}"
  for host in $IPV6_TARGETS; do
    capture "ping/ipv6-$(safe_name "$host").txt" ping6 -c 5 "$host"
  done
  if have dig; then
    capture ipv6-dns-resolution.txt dig AAAA "$DOMAIN" +time=2 +tries=1 +noall +answer +stats
  else
    echo "dig not found; IPv6 DNS resolution unavailable" >"${OUT_DIR}/ipv6-dns-resolution.txt"
  fi
  if have networkQuality && [[ -n "${1:-}" ]]; then
    capture networkquality-ipv6.txt networkQuality -I "$1" -s -c
  fi
}

pmtud_test() {
  local target="$1"
  local label="$2"
  local outfile="${OUT_DIR}/pmtud-${label}.txt"
  local sizes=(1472 1452 1420 1400 1380 1350 1300 1200)
  local size result status

  {
    echo "=== PMTUD test to ${target} ==="
    echo "Payload sizes include IPv4 ICMP overhead separately; MTU estimate is payload + 28 bytes."
    echo
    for size in "${sizes[@]}"; do
      set +e
      if [[ "$OS_NAME" == "Darwin" ]]; then
        result="$(run_limited 5 ping -D -s "$size" -c 1 -W 2000 "$target")"
      else
        result="$(run_limited 5 ping -M "do" -s "$size" -c 1 -W 2 "$target")"
      fi
      status="$?"
      set -e
      if [[ "$status" -eq 0 ]] && printf '%s\n' "$result" | grep -Eq '1 received|1 packets received|0% packet loss'; then
        echo "Max payload size: ${size} (MTU: $((size + 28)))"
        echo
        echo "Winning command output:"
        printf '%s\n' "$result" | head -c "$MAX_BYTES"
        return 0
      fi
      echo "Size ${size}: blocked or lost with DF set"
    done
    echo
    echo "No tested payload size succeeded. This can indicate ICMP filtering, a down target, or a severe PMTUD issue."
  } | head -c "$MAX_BYTES" >"$outfile"
}

pmtud_tests() {
  local router="$1"
  if [[ -n "$router" ]]; then
    pmtud_test "$router" "gateway-$(safe_name "$router")"
  else
    echo "No default gateway found; gateway PMTUD unavailable" >"${OUT_DIR}/pmtud-gateway.txt"
  fi
  pmtud_test "1.1.1.1" "cloudflare"
}

bufferbloat_check() {
  local router="$1"
  local outfile="${OUT_DIR}/bufferbloat-check.txt"
  local baseline avg

  {
    echo "=== Bufferbloat Quick Check ==="
    if [[ -z "$router" ]]; then
      echo "No default gateway found; baseline gateway latency unavailable."
    else
      set +e
      baseline="$(run_limited 10 ping -c 10 -q "$router")"
      set -e
      avg="$(printf '%s\n' "$baseline" | awk -F'/' '/round-trip|rtt/{print $5; exit}')"
      echo "Baseline latency to gateway: ${avg:-unavailable}ms"
    fi
    echo
    echo "This audit does not create artificial download/upload load."
    echo "Manual quick test: ping the gateway while a large upload/download is active."
    echo "Latency increase >30ms usually indicates visible bufferbloat; >100ms is severe."
    echo "Recommended router-side mitigations: fq_codel or CAKE with measured bandwidth shaping."
    echo "Full test when available: flent rrul -p all_scaled -l 60 -H netperf-eu.bufferbloat.net"
  } | head -c "$MAX_BYTES" >"$outfile"
}

mtr_tests() {
  if have mtr; then
    capture mtr-cloudflare.txt mtr -r -c 10 -w 1.1.1.1
    capture mtr-google.txt mtr -r -c 10 -w 8.8.8.8
  else
    echo "mtr not installed; path analysis skipped. Linux: apt install mtr-tiny. macOS: brew install mtr." >"${OUT_DIR}/mtr-unavailable.txt"
  fi
}

linux_sysctl_snapshot() {
  local outfile="${OUT_DIR}/sysctl-tcp-qdisc.txt"
  local keys=(
    net.ipv4.tcp_available_congestion_control
    net.ipv4.tcp_congestion_control
    net.core.default_qdisc
  )
  local key proc_path
  {
    echo "# command: sysctl/procfs TCP and qdisc snapshot"
    echo "# captured_at: $(timestamp_iso)"
    echo
    for key in "${keys[@]}"; do
      if have sysctl; then
        sysctl "$key" 2>/dev/null || true
      else
        proc_path="/proc/sys/${key//./\/}"
        if [[ -r "$proc_path" ]]; then
          printf '%s = %s\n' "$key" "$(<"$proc_path")"
        else
          printf '%s = unavailable\n' "$key"
        fi
      fi
    done
  } | head -c "$MAX_BYTES" >"$outfile"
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
  ipv6_tests_macos "$default_iface"
  pmtud_tests "$router"
  dns_tests "$resolvers"
  dns_benchmark "$resolvers"
  bufferbloat_check "$router"
  mtr_tests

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
  linux_sysctl_snapshot
  capture_sh qdisc.txt "tc qdisc show 2>/dev/null || true"
  capture_sh sockets.txt "ss -tuna 2>/dev/null | head -c ${MAX_BYTES}"
  capture_sh tcp-socket-details.txt "ss -ti 2>/dev/null | head -c ${MAX_BYTES}"
  capture_sh interface-stats.txt "ip -s link show 2>/dev/null | head -c ${MAX_BYTES}"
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
  if have ethtool; then
    while read -r iface; do
      [[ -n "$iface" ]] || continue
      capture_sh "ethtool-stats-${iface}.txt" "ethtool -S ${iface} 2>/dev/null | head -c ${MAX_BYTES}"
    done < <(ip -o link show up 2>/dev/null | awk -F': ' '{print $2}' | cut -d@ -f1 | grep -v '^lo$' | head -5)
  fi

  ping_targets "$router"
  ipv6_tests_linux
  pmtud_tests "$router"
  dns_tests "$resolvers"
  dns_benchmark "$resolvers"
  bufferbloat_check "$router"
  mtr_tests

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

case "$OS_NAME" in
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
