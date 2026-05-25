# macOS Network Procedure

This reference expands the skill workflow for agents that cannot run the bundled scripts.

## Before Baseline

Use output caps for potentially large commands:

```bash
networkQuality -v 2>&1 | head -c 4000
route -n get default 2>&1 | head -c 4000
scutil --nwi 2>&1 | head -c 4000
scutil --dns 2>&1 | head -c 4000
scutil --proxy 2>&1 | head -c 4000
networksetup -listnetworkserviceorder 2>&1 | head -c 4000
ifconfig 2>&1 | head -c 4000
```

Find the default router:

```bash
route -n get default 2>/dev/null | awk '/gateway:/{print $2; exit}'
```

Ping the router and public DNS:

```bash
ping -c 20 -i 0.2 ROUTER_IP 2>&1 | head -c 4000
ping -c 20 -i 0.2 1.1.1.1 2>&1 | head -c 4000
ping -c 20 -i 0.2 8.8.8.8 2>&1 | head -c 4000
```

Measure DNS:

```bash
dig @RESOLVER www.apple.com A +time=2 +tries=1 +stats +noall +answer 2>&1 | head -c 4000
dig @1.1.1.1 www.apple.com A +time=2 +tries=1 +stats +noall +answer 2>&1 | head -c 4000
dig @8.8.8.8 www.apple.com A +time=2 +tries=1 +stats +noall +answer 2>&1 | head -c 4000
```

## Wi-Fi Quality

On modern macOS the `airport` binary is usually here:

```bash
AIRPORT=/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport
"$AIRPORT" -I 2>&1 | head -c 4000
"$AIRPORT" -s 2>&1 | head -c 12000
```

Key signals:

- RSSI closer to 0 is better. Around `-30` to `-55 dBm` is strong; below `-70 dBm` is often unstable.
- Noise closer to `-90 dBm` is better. A small RSSI/noise gap indicates poor SNR.
- Low Tx Rate, crowded 2.4 GHz, or overlapping channels point to RF interference.
- If the Mac supports 5 GHz or 6 GHz and is stuck on crowded 2.4 GHz, prefer band steering or AP-side configuration over local hacks.

## VPN, Proxy, and TUN Routing

Check for local route interception:

```bash
scutil --nwi 2>&1 | head -c 4000
scutil --proxy 2>&1 | head -c 4000
ifconfig 2>&1 | grep -E '^(utun|ppp|tap|tun|wg|bridge)' -A 3 2>&1 | head -c 4000
ps aux 2>&1 | grep -Ei 'vpn|tailscale|wireguard|openvpn|shadowrocket|stash|clash|surge|sing-box|xray|v2ray|icloud|dropbox|baidu|onedrive|aria2|qbittorrent|transmission' | grep -v grep | head -c 4000
```

If a tunnel owns the default route, do not treat public ping or DNS timings as raw ISP evidence unless the user agrees to test with the tunnel off.

## Reversible Fix Patterns

Record original state first:

```bash
networksetup -listnetworkserviceorder 2>&1 | head -c 4000
networksetup -getdnsservers "Wi-Fi" 2>&1 | head -c 4000
```

Put active service first. Include every service name in the desired order:

```bash
networksetup -ordernetworkservices "Wi-Fi" "Ethernet" "Other Service"
```

Disable an unused service without deleting it:

```bash
networksetup -setnetworkserviceenabled "Unused Service" off
```

Set faster DNS after measuring:

```bash
networksetup -setdnsservers "Wi-Fi" 1.1.1.1 1.0.0.1
```

Restore automatic DNS:

```bash
networksetup -setdnsservers "Wi-Fi" Empty
```

Flush DNS and mDNS cache only after approval:

```bash
sudo dscacheutil -flushcache
sudo killall -HUP mDNSResponder
```

## After Baseline

Repeat the before commands after each change set. Compare:

- networkQuality downlink/uplink.
- Idle latency and loaded latency/responsiveness.
- Router ping packet loss and average latency.
- Public ping packet loss and average latency.
- DNS query times by resolver.

If results are mixed, do not overstate success. Report exactly what improved, worsened, or stayed inconclusive.
