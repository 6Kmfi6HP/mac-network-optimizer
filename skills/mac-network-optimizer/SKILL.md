---
name: mac-network-optimizer
description: Diagnose and safely optimize macOS network speed and stability. Use when a user asks to improve Wi-Fi/Ethernet speed, DNS latency, packet loss, proxy/VPN/TUN routing, networkQuality, scutil, networksetup, or background bandwidth issues without destructive resets.
license: MIT
metadata:
  version: "0.1.0"
  author: "6Kmfi6HP"
  compatibility: "macOS 12+ recommended; uses networkQuality, scutil, route, networksetup, ping, dig, ifconfig, nettop, and airport when available."
---

# Mac Network Optimizer

## Overview

Use this skill to improve the current Mac's network experience without jumping straight to resets. The workflow is deliberately conservative: diagnose first, make the smallest reversible change that the evidence supports, then re-test and compare.

This skill is primarily for macOS. On Linux, Windows, routers, or cloud servers, do not run the macOS commands; adapt the process conceptually and say which commands are not applicable.

## Safety Contract

Follow these rules before any network-changing command:

1. Do not run destructive resets such as wiping network locations, deleting services, deleting VPN profiles, or factory-resetting network configuration.
2. Do not use `sudo`, change DNS, change service order, disable a network service, stop VPN/proxy processes, or flush mDNS/DNS caches until the user has seen the risk and approved the action.
3. If the session is remote, or if the active route might depend on VPN, Tailscale, WireGuard, Shadowrocket, Stash, Clash, Surge, or another tunnel, warn that changes can disconnect the session.
4. Prefer reversible operations: reorder services instead of deleting them, disable obsolete services instead of removing them, and record the original DNS/service order before changing it.
5. When command output may be large, cap it: `COMMAND 2>&1 | head -c 4000`.

## Fast Path

If the user asks to optimize this Mac now:

1. Confirm the host is macOS with `uname -s`.
2. Run the before audit:
   `skills/mac-network-optimizer/scripts/macos-network-audit.sh before`
3. Read the generated `SUMMARY.md` and relevant raw files.
4. Identify whether the bottleneck is likely real WAN, Wi-Fi RF quality, DNS, proxy/VPN/TUN routing, MTU/packet loss, service order, or background traffic.
5. Propose only the minimal safe changes supported by the data and ask before any change that needs sudo or can affect routing.
6. Run the after audit:
   `skills/mac-network-optimizer/scripts/macos-network-audit.sh after`
7. Compare:
   `python3 skills/mac-network-optimizer/scripts/compare-network-runs.py <before-dir> <after-dir>`
8. Report the top 3 findings, fixed items, and remaining manual recommendations.

If the bundled scripts are not available from the current agent environment, use [the manual procedure](references/macos-network-procedure.md).

## Required Diagnostics

Always collect a before baseline before changing anything:

- `networkQuality -v` for downlink, uplink, idle latency, and loaded latency/responsiveness.
- DNS query timing against the current resolvers and at least two public resolvers.
- Ping to the default router.
- Ping to public DNS addresses such as `1.1.1.1` and `8.8.8.8`.
- `scutil --nwi`, `route -n get default`, `scutil --dns`, and `scutil --proxy`.
- Wi-Fi quality: band/channel, RSSI, noise, Tx Rate, PHY mode, and surrounding networks when available.
- MTU, packet loss, mDNS/DNS cache state, and network service order.
- High-traffic or route-controlling background processes.

## Evidence Interpretation

Use this triage map:

- Router ping bad: likely Wi-Fi/RF, Ethernet, local gateway, or LAN congestion.
- Router ping good but public ping bad: likely ISP/WAN, VPN route, MTU, or upstream congestion.
- Public ping good but DNS slow: DNS resolver choice, DNS proxy, VPN DNS, or captive/enterprise resolver issue.
- `scutil --nwi` or `ifconfig` shows `utun`/tunnel default route: separate tunnel performance from true WAN performance.
- Low RSSI, high noise, low Tx Rate, crowded 2.4 GHz channels: prefer 5 GHz/6 GHz, move AP/client, or reduce interference before changing system settings.
- Service order puts a stale VPN, bridge, Thunderbolt, or inactive service above active Wi-Fi/Ethernet: reorder active physical service first.

## Allowed Low-Risk Fixes

Only apply these after explaining the change and getting approval:

- Put the actively used Wi-Fi or Ethernet service first in network service order.
- Disable clearly unused pseudo/legacy services, but never delete their configuration.
- Set DNS servers only after measured DNS latency supports the change. Record original DNS first.
- Flush DNS and mDNS cache after DNS changes or cache suspicion.
- Ask the user to pause or quit bandwidth-heavy background apps; do not kill important apps without explicit approval.

Never claim the network is fixed until the after audit has been run and compared with before.

## Final Report Shape

End with:

- A before/after table for downlink, uplink, idle latency, loaded latency/responsiveness, router packet loss/latency, public packet loss/latency, and DNS timing when available.
- The 3 main problems found, ranked by confidence and impact.
- Changes made, including exact original values where applicable.
- Items not fixed automatically and the recommended manual next step.
- Any residual risk, especially VPN/proxy/remote-session uncertainty.
