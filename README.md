![Network Optimizer Skill hero](assets/network-optimizer-skill-hero.png)

# Network Optimizer Skill

Safe cross-platform network diagnostics and reversible network tuning as an Agent Skill.

[Changelog](CHANGELOG.md) · [Previous release v0.2.0](https://github.com/6Kmfi6HP/network-optimizer-skill/releases/tag/v0.2.0) · [Launch discussion](https://github.com/6Kmfi6HP/network-optimizer-skill/discussions/1) · [Promotion kit](PROMOTION.md)

The skill turns a network-tuning request into a repeatable workflow:

- Run a before baseline first.
- Separate real WAN/LAN problems from local proxy, VPN, tunnel, or DNS effects.
- Check Wi-Fi/Ethernet quality, DNS latency, MTU, packet loss, service priority, route selection, and background traffic.
- Check IPv6 reachability, PMTUD, DNS resolver benchmarks, bufferbloat clues, and Linux per-socket TCP details where available.
- Support macOS, Linux, and Windows diagnostics.
- Support Linux BBR, BBR+FQ, and advanced extended TCP tuning with compatibility checks, backups, post-apply verification, and explicit approval.
- Run an after baseline and compare results before claiming improvement.

## Install

### Codex plugin

This repository includes a Codex plugin manifest at `.codex-plugin/plugin.json` and a Codex marketplace at `.agents/plugins/marketplace.json`.

```bash
codex plugin marketplace add 6Kmfi6HP/network-optimizer-skill
codex plugin add network-optimizer-skill@network-optimizer-skill
```

You can also install it interactively from the `Network Optimizer Skill` marketplace tab in `/plugins`.

### Claude Code plugin

This repository includes a Claude Code plugin manifest at `.claude-plugin/plugin.json` and a Claude marketplace at `.claude-plugin/marketplace.json`.

Inside Claude Code:

```text
/plugin marketplace add 6Kmfi6HP/network-optimizer-skill
/plugin install network-optimizer-skill@network-optimizer-skill
/reload-plugins
```

For local development:

```bash
claude --plugin-dir ./network-optimizer-skill
```

### Other Agent Skills clients

This skill follows the Agent Skills directory shape:

```text
skills/network-optimizer-skill/
  SKILL.md
  scripts/
  references/
  assets/
```

Copy `skills/network-optimizer-skill` into the skill directory supported by your agent client, or use the helper:

```bash
git clone https://github.com/6Kmfi6HP/network-optimizer-skill.git
cd network-optimizer-skill
./install.sh agents-user
./install.sh uninstall agents-user
```

## Use

Ask your agent:

```text
Use Network Optimizer Skill to diagnose and safely improve this computer's network speed and stability.
```

The skill prefers these bundled helpers when available:

```bash
# macOS or Linux diagnostics
skills/network-optimizer-skill/scripts/network-audit.sh before
skills/network-optimizer-skill/scripts/network-audit.sh after

# Windows diagnostics
powershell -ExecutionPolicy Bypass -File skills/network-optimizer-skill/scripts/windows-network-audit.ps1 -Phase before
powershell -ExecutionPolicy Bypass -File skills/network-optimizer-skill/scripts/windows-network-audit.ps1 -Phase after

# Compare before/after audit directories
python3 skills/network-optimizer-skill/scripts/compare-network-runs.py BEFORE_DIR AFTER_DIR
python3 skills/network-optimizer-skill/scripts/compare-network-runs.py --format json BEFORE_DIR AFTER_DIR
python3 skills/network-optimizer-skill/scripts/compare-network-runs.py --format html -o report.html BEFORE_DIR AFTER_DIR

# Linux BBR/FQ diagnosis and explicit apply modes
skills/network-optimizer-skill/scripts/linux-bbr-fq.sh diagnose
skills/network-optimizer-skill/scripts/linux-bbr-fq.sh plan bbr
skills/network-optimizer-skill/scripts/linux-bbr-fq.sh plan bbr-fq
skills/network-optimizer-skill/scripts/linux-bbr-fq.sh plan extended
sudo skills/network-optimizer-skill/scripts/linux-bbr-fq.sh apply bbr-fq
```

## Linux BBR/FQ Scope

The Linux optimization branch is intentionally narrow and evidence-driven:

- `bbr` means `net.ipv4.tcp_congestion_control=bbr`.
- `bbr-fq` means `net.ipv4.tcp_congestion_control=bbr` plus `net.core.default_qdisc=fq`.
- `extended` means `bbr-fq` plus reviewed server TCP buffer, PMTUD recovery, backlog, and Fast Open sysctls.
- The helper checks kernel support, reports container/namespace context, and tries to load `tcp_bbr` only in apply mode.
- The helper writes one managed sysctl file: `/etc/sysctl.d/90-network-optimizer-bbr.conf`.
- The helper records a backup in `/var/tmp/network-optimizer-skill-bbr-backup-*.env`.
- The helper verifies applied values and warns when a container, provider policy, or kernel support prevents a setting from taking effect.
- It does not silently replace live interface qdiscs with `tc qdisc replace`; that can disrupt traffic and must be a separate, explicit operator decision.
- It does not infer BBRv3 from a kernel version alone; verify vendor kernel source or the Google BBR v3 release branch before making BBRv3-specific claims.

## Safety

The skill is intentionally conservative:

- No destructive network resets.
- No deleting network services, routes, VPN profiles, or firewall rules.
- No `sudo`, DNS changes, service-order changes, disabling services, BBR/FQ changes, cache flushes, or process stops without explaining risk and asking first.
- No `extended` TCP sysctl apply unless the user explicitly approves the full sysctl list.
- Reversible changes only, with original state recorded.
- Special warnings for SSH/remote sessions and VPN/Tailscale/WireGuard/Shadowrocket/Stash/Clash/Surge-style routing.

## Project Layout

```text
.codex-plugin/plugin.json                  Codex plugin manifest
.agents/plugins/marketplace.json           Codex repo marketplace
.claude-plugin/plugin.json                 Claude Code plugin manifest
.claude-plugin/marketplace.json            Claude Code marketplace
PROMOTION.md                               Launch links and shareable copy
skills/network-optimizer-skill/SKILL.md    Cross-agent skill
skills/network-optimizer-skill/scripts/    Audit, BBR/FQ, and comparison helpers
skills/network-optimizer-skill/references/ Evidence-backed procedures
```

## References Used

- OpenAI Codex Agent Skills and plugin distribution docs: https://developers.openai.com/codex/skills
- OpenAI Codex plugin build docs: https://developers.openai.com/codex/plugins/build
- Claude Code plugin docs: https://code.claude.com/docs/en/plugins
- Agent Skills specification: https://agentskills.io/specification
- Linux `default_qdisc` sysctl docs: https://www.kernel.org/doc/html/latest/admin-guide/sysctl/net.html
- Linux `tcp_congestion_control` sysctl docs: https://www.kernel.org/doc/html/latest/networking/ip-sysctl.html
- `tc-fq(8)` manual: https://www.man7.org/linux/man-pages/man8/FQ.8.html
- Google BBR quick start: https://github.com/google/bbr/blob/master/Documentation/bbr-quick-start.md
- Google TCP BBR v3 release: https://github.com/google/bbr/blob/v3/README.md
- Microsoft `Test-NetConnection`: https://learn.microsoft.com/en-us/powershell/module/nettcpip/test-netconnection
- Microsoft DNS client cmdlets: https://learn.microsoft.com/en-us/powershell/module/dnsclient/
