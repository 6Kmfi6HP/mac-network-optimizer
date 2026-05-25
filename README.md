# Mac Network Optimizer

Safe macOS network diagnostics and low-risk optimization as an Agent Skill.

The skill turns a network-tuning prompt into a repeatable agent workflow:

- Run a before baseline first.
- Separate real WAN problems from local proxy, VPN, and TUN routing.
- Check Wi-Fi RF quality, DNS latency, MTU, packet loss, service order, and background traffic.
- Make only reversible, low-risk changes after user approval.
- Run an after baseline and compare results before claiming success.

## Install

### Codex plugin

This repository includes a Codex plugin manifest at `.codex-plugin/plugin.json` and a Codex marketplace at `.agents/plugins/marketplace.json`.

```bash
codex plugin marketplace add 6Kmfi6HP/mac-network-optimizer
codex plugin add mac-network-optimizer@mac-network-optimizer
codex
/plugins
```

You can also install it interactively from the `Mac Network Optimizer` marketplace tab in `/plugins`.

For local standalone use without the plugin browser:

```bash
git clone https://github.com/6Kmfi6HP/mac-network-optimizer.git
cd mac-network-optimizer
./install.sh codex-user
```

### Claude Code plugin

This repository includes a Claude Code plugin manifest at `.claude-plugin/plugin.json` and a Claude marketplace at `.claude-plugin/marketplace.json`.

Inside Claude Code:

```text
/plugin marketplace add 6Kmfi6HP/mac-network-optimizer
/plugin install mac-network-optimizer@mac-network-optimizer
/reload-plugins
```

For local development:

```bash
claude --plugin-dir ./mac-network-optimizer
```

For standalone skill installation:

```bash
git clone https://github.com/6Kmfi6HP/mac-network-optimizer.git
cd mac-network-optimizer
./install.sh claude-user
```

### Other Agent Skills clients

This skill follows the open Agent Skills directory shape:

```text
skills/mac-network-optimizer/
  SKILL.md
  scripts/
  references/
  assets/
```

Copy `skills/mac-network-optimizer` into the skill directory supported by your agent client. The helper below installs to the common user-level Agent Skills location:

```bash
./install.sh agents-user
```

## Use

Ask your agent:

```text
Use Mac Network Optimizer to diagnose and safely improve this Mac's network speed and stability.
```

The skill will prefer the bundled audit script:

```bash
skills/mac-network-optimizer/scripts/macos-network-audit.sh before
skills/mac-network-optimizer/scripts/macos-network-audit.sh after
python3 skills/mac-network-optimizer/scripts/compare-network-runs.py BEFORE_DIR AFTER_DIR
```

## Safety

The skill is intentionally conservative:

- No destructive network resets.
- No deleting network services or VPN profiles.
- No `sudo`, DNS changes, service-order changes, disabling services, or stopping VPN/proxy processes without explaining risk and asking first.
- Reversible changes only, with original state recorded.
- Special warnings for remote sessions and VPN/Tailscale/WireGuard/Shadowrocket/Stash/Clash/Surge-style routing.

## Project Layout

```text
.codex-plugin/plugin.json              Codex plugin manifest
.agents/plugins/marketplace.json       Codex repo marketplace
.claude-plugin/plugin.json             Claude Code plugin manifest
.claude-plugin/marketplace.json        Claude Code marketplace
skills/mac-network-optimizer/SKILL.md  Cross-agent skill
skills/mac-network-optimizer/scripts/  Audit and comparison helpers
skills/mac-network-optimizer/references/
```

## References

- OpenAI Codex Agent Skills and plugin distribution docs: https://developers.openai.com/codex/skills
- OpenAI Codex plugin build docs: https://developers.openai.com/codex/plugins/build
- Claude Code plugin docs: https://code.claude.com/docs/en/plugins
- Claude Code plugin reference: https://code.claude.com/docs/en/plugins-reference
- Agent Skills specification: https://agentskills.io/specification
