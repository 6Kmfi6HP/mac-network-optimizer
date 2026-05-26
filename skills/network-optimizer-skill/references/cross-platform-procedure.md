# Cross-Platform Network Procedure

Use this reference when the bundled scripts cannot run or when an agent needs to adapt the workflow manually.

## Common Before Baseline

Always capture before data before changes:

- OS and kernel/build version.
- Active interfaces and link state.
- Default route/gateway.
- DNS servers and resolver behavior.
- Proxy/VPN/tunnel state.
- Gateway ping and public ping.
- IPv6 address/default-route/reachability when available.
- DNS lookup timing.
- MTU, PMTUD, packet loss, and latency under load.
- Background traffic/processes.

Use output caps for potentially large commands.

## macOS

```bash
networkQuality -v 2>&1 | head -c 4000
route -n get default 2>&1 | head -c 4000
scutil --nwi 2>&1 | head -c 4000
scutil --dns 2>&1 | head -c 4000
scutil --proxy 2>&1 | head -c 4000
networksetup -listnetworkserviceorder 2>&1 | head -c 4000
ifconfig 2>&1 | head -c 4000
route -n get -inet6 default 2>&1 | head -c 4000
ping6 -c 5 2606:4700:4700::1111 2>&1 | head -c 4000
dig AAAA example.com +stats 2>&1 | head -c 4000
```

Wi-Fi details when available:

```bash
AIRPORT=/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport
"$AIRPORT" -I 2>&1 | head -c 4000
"$AIRPORT" -s 2>&1 | head -c 12000
```

MTU and PMTUD probes:

```bash
GATEWAY=$(route -n get default 2>/dev/null | awk '/gateway:/{print $2; exit}')
ping -D -s 1472 -c 1 -W 2000 1.1.1.1 2>&1 | head -c 4000
ping -D -s 1400 -c 1 -W 2000 1.1.1.1 2>&1 | head -c 4000
test -n "$GATEWAY" && ping -D -s 1472 -c 1 -W 2000 "$GATEWAY" 2>&1 | head -c 4000
```

Safe macOS changes after approval:

- Reorder network services with `networksetup -ordernetworkservices`.
- Disable unused services with `networksetup -setnetworkserviceenabled SERVICE off`.
- Set or restore DNS with `networksetup -setdnsservers`.
- Flush DNS/mDNS cache with `sudo dscacheutil -flushcache` and `sudo killall -HUP mDNSResponder`.

## Linux

```bash
uname -a 2>&1 | head -c 4000
cat /etc/os-release 2>&1 | head -c 4000
ip -br addr 2>&1 | head -c 4000
ip route show default 2>&1 | head -c 4000
ip route get 1.1.1.1 2>&1 | head -c 4000
ip -6 addr show 2>&1 | head -c 4000
ip -6 route show default 2>&1 | head -c 4000
ping -6 -c 5 -W 2 2606:4700:4700::1111 2>&1 | head -c 4000
dig AAAA example.com +stats 2>&1 | head -c 4000
ss -tuna 2>&1 | head -c 4000
ss -ti 2>&1 | head -c 4000
tc qdisc show 2>&1 | head -c 4000
ip -s link show 2>&1 | head -c 4000
sysctl net.ipv4.tcp_available_congestion_control net.ipv4.tcp_congestion_control net.core.default_qdisc 2>&1 | head -c 4000
```

If `sysctl` is unavailable on a minimal system, read the procfs files directly:

```bash
for key in net.ipv4.tcp_available_congestion_control net.ipv4.tcp_congestion_control net.core.default_qdisc; do
  path="/proc/sys/${key//./\/}"
  test -r "$path" && printf '%s = %s\n' "$key" "$(cat "$path")"
done 2>&1 | head -c 4000
```

Resolver data:

```bash
resolvectl status 2>&1 | head -c 8000
cat /etc/resolv.conf 2>&1 | head -c 4000
```

NetworkManager and Wi-Fi details when available:

```bash
nmcli device status 2>&1 | head -c 4000
nmcli -f GENERAL,IP4,IP6 device show 2>&1 | head -c 12000
iw dev 2>&1 | head -c 4000
```

MTU and PMTUD probes:

```bash
GATEWAY=$(ip route show default 2>/dev/null | awk '{for (i=1;i<=NF;i++) if ($i=="via") {print $(i+1); exit}}')
ping -M do -s 1472 -c 1 -W 2 1.1.1.1 2>&1 | head -c 4000
ping -M do -s 1400 -c 1 -W 2 1.1.1.1 2>&1 | head -c 4000
test -n "$GATEWAY" && ping -M do -s 1472 -c 1 -W 2 "$GATEWAY" 2>&1 | head -c 4000
```

Path analysis when available:

```bash
mtr -r -c 10 -w 1.1.1.1 2>&1 | head -c 4000
```

Safe Linux changes after approval:

- Adjust DNS through the active manager, such as NetworkManager profile settings, systemd-resolved, or distro-specific config. Avoid editing `/etc/resolv.conf` directly if it is generated.
- Adjust route metrics through NetworkManager or systemd-networkd rather than ad hoc route deletion.
- Apply BBR/FQ only through `scripts/linux-bbr-fq.sh` or an equivalent backup-and-restore sysctl workflow.
- Avoid blanket sysctl tuning lists. Only change the parameters tied to the diagnosis.
- Treat `scripts/linux-bbr-fq.sh plan extended` as an advanced server profile, not a default recommendation.

WSL2 notes:

- WSL2 is usually behind a virtual NAT. Compare Windows host DNS/routes and WSL2 DNS/routes before blaming the Linux guest.
- Do not apply Linux BBR/FQ tuning inside WSL2 as a host network optimization; tune the Windows host or upstream router instead.

## Windows

Run diagnostics in PowerShell:

```powershell
Get-NetAdapter | Format-Table -AutoSize
Get-NetIPConfiguration
Get-NetRoute -DestinationPrefix "0.0.0.0/0"
Get-DnsClientServerAddress
Get-NetRoute -AddressFamily IPv6 -DestinationPrefix "::/0"
netsh winhttp show proxy
netsh int tcp show global
Get-NetTCPSetting
Get-NetOffloadGlobalSetting
Get-VpnConnection -AllUserConnection -ErrorAction SilentlyContinue
Test-NetConnection -ComputerName 1.1.1.1 -InformationLevel Detailed
Test-NetConnection -ComputerName 2606:4700:4700::1111 -InformationLevel Detailed
Resolve-DnsName -Name www.microsoft.com -Type A -DnsOnly
Resolve-DnsName -Name www.microsoft.com -Type AAAA -DnsOnly
ping -f -l 1472 1.1.1.1 -n 1
ping -f -l 1400 1.1.1.1 -n 1
```

Safe Windows changes after approval:

- Set DNS with `Set-DnsClientServerAddress`; use `-Validate` when practical.
- Restore DHCP-provided DNS with `Set-DnsClientServerAddress -ResetServerAddresses`.
- Clear DNS cache with `Clear-DnsClientCache`.
- Adjust interface metric only after recording `Get-NetIPInterface`.
- Do not run `netsh winsock reset`, delete adapters, or reset the network stack unless the user explicitly requests a destructive reset.

## DNS Timing

Prefer `dig` where available:

```bash
dig @1.1.1.1 www.apple.com A +time=2 +tries=1 +noall +answer +stats 2>&1 | head -c 4000
dig @8.8.8.8 www.apple.com A +time=2 +tries=1 +noall +answer +stats 2>&1 | head -c 4000
dig @9.9.9.9 www.apple.com A +time=2 +tries=1 +noall +answer +stats 2>&1 | head -c 4000
```

On Windows, use `Measure-Command` around `Resolve-DnsName`:

```powershell
Measure-Command { Resolve-DnsName -Name www.microsoft.com -Server 1.1.1.1 -Type A -DnsOnly }
```

## Bufferbloat

Quick manual check:

```bash
# Terminal 1: keep this running and watch latency.
ping GATEWAY 2>&1 | head -c 4000

# Terminal 2: create normal user-driven load, such as a speed test or large upload/download.
```

If gateway latency rises by more than 30ms under load, bufferbloat is likely visible. If it rises by more than 100ms, it is severe. Prefer fixing the bottleneck router with fq_codel or CAKE and measured bandwidth shaping.

When available, `flent rrul` gives a more complete result:

```bash
flent rrul -p all_scaled -l 60 -H netperf-eu.bufferbloat.net 2>&1 | head -c 4000
```

## After Baseline

Repeat the same checks after approved changes. Compare:

- Throughput/responsiveness if available.
- Gateway packet loss and average latency.
- Public packet loss and average latency.
- DNS query time.
- IPv6 reachability and DNS behavior.
- PMTUD result and interface error/drop counters.
- Active route/interface/proxy/VPN state.
- Linux BBR/FQ state when relevant.

If results are mixed, report exactly what improved, worsened, or stayed inconclusive.
