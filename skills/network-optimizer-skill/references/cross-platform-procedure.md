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
- DNS lookup timing.
- MTU and packet loss.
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
```

Wi-Fi details when available:

```bash
AIRPORT=/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport
"$AIRPORT" -I 2>&1 | head -c 4000
"$AIRPORT" -s 2>&1 | head -c 12000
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
ss -tuna 2>&1 | head -c 4000
tc qdisc show 2>&1 | head -c 4000
sysctl net.ipv4.tcp_available_congestion_control net.ipv4.tcp_congestion_control net.core.default_qdisc 2>&1 | head -c 4000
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

Safe Linux changes after approval:

- Adjust DNS through the active manager, such as NetworkManager profile settings, systemd-resolved, or distro-specific config. Avoid editing `/etc/resolv.conf` directly if it is generated.
- Adjust route metrics through NetworkManager or systemd-networkd rather than ad hoc route deletion.
- Apply BBR/FQ only through `scripts/linux-bbr-fq.sh` or an equivalent backup-and-restore sysctl workflow.
- Avoid blanket sysctl tuning lists. Only change the parameters tied to the diagnosis.

## Windows

Run diagnostics in PowerShell:

```powershell
Get-NetAdapter | Format-Table -AutoSize
Get-NetIPConfiguration
Get-NetRoute -DestinationPrefix "0.0.0.0/0"
Get-DnsClientServerAddress
netsh winhttp show proxy
Get-VpnConnection -AllUserConnection -ErrorAction SilentlyContinue
Test-NetConnection -ComputerName 1.1.1.1 -InformationLevel Detailed
Resolve-DnsName -Name www.microsoft.com -Type A -DnsOnly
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
dig @1.1.1.1 www.apple.com A +time=2 +tries=1 +stats +noall +answer 2>&1 | head -c 4000
dig @8.8.8.8 www.apple.com A +time=2 +tries=1 +stats +noall +answer 2>&1 | head -c 4000
```

On Windows, use `Measure-Command` around `Resolve-DnsName`:

```powershell
Measure-Command { Resolve-DnsName -Name www.microsoft.com -Server 1.1.1.1 -Type A -DnsOnly }
```

## After Baseline

Repeat the same checks after approved changes. Compare:

- Throughput/responsiveness if available.
- Gateway packet loss and average latency.
- Public packet loss and average latency.
- DNS query time.
- Active route/interface/proxy/VPN state.
- Linux BBR/FQ state when relevant.

If results are mixed, report exactly what improved, worsened, or stayed inconclusive.
