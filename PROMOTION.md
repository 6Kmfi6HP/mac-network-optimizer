# Promotion Kit

Public project links:

- Repository: https://github.com/6Kmfi6HP/network-optimizer-skill
- Release: https://github.com/6Kmfi6HP/network-optimizer-skill/releases/tag/v0.2.0
- Launch discussion: https://github.com/6Kmfi6HP/network-optimizer-skill/discussions/1
- Codex awesome-list PR: https://github.com/ComposioHQ/awesome-codex-skills/pull/81
- Claude Skills awesome-list PR: https://github.com/ComposioHQ/awesome-claude-skills/pull/910

## Short Pitch

Network Optimizer Skill is a cross-agent skill/plugin for safe network diagnostics and reversible tuning. It runs before/after audits across macOS, Linux, and Windows, separates real network issues from DNS/proxy/VPN/tunnel effects, and adds Linux BBR/BBR+FQ plan/apply/restore helpers with backups and explicit approval.

## One-Line Pitch

Safe cross-platform network diagnostics and Linux BBR/FQ tuning for Codex, Claude Code, and Agent Skills.

## Install Snippets

Codex:

```bash
codex plugin marketplace add 6Kmfi6HP/network-optimizer-skill
codex plugin add network-optimizer-skill@network-optimizer-skill
```

Claude Code:

```text
/plugin marketplace add 6Kmfi6HP/network-optimizer-skill
/plugin install network-optimizer-skill@network-optimizer-skill
/reload-plugins
```

## X / LinkedIn Post

I released Network Optimizer Skill: a safe network troubleshooting skill/plugin for Codex, Claude Code, and Agent Skills.

It runs before/after audits across macOS, Linux, and Windows, checks DNS/proxy/VPN/tunnel effects, and includes Linux BBR + BBR/FQ tuning with backups and restore.

Repo: https://github.com/6Kmfi6HP/network-optimizer-skill

## Hacker News / Forum Post

Title:

```text
Show HN: Network Optimizer Skill - safe network diagnostics for coding agents
```

Body:

```text
I built Network Optimizer Skill, a cross-agent skill/plugin for network troubleshooting.

The idea is to make agents diagnose first, apply only minimal reversible changes, and re-test before claiming improvement. It supports macOS, Linux, and Windows audits, detects DNS/proxy/VPN/tunnel-related issues, and includes Linux BBR / BBR+FQ helpers with backups and restore.

It installs as a Codex plugin, Claude Code plugin, or standard Agent Skill:

https://github.com/6Kmfi6HP/network-optimizer-skill

Feedback welcome, especially from people running agents on VPS/server environments where BBR/FQ tuning can be useful but risky if applied blindly.
```

## Reddit / Community Post

```text
I released Network Optimizer Skill, a cross-agent skill/plugin for safe network diagnostics and reversible tuning.

It is designed around "diagnose first, minimal reversible change, re-test after":

- macOS/Linux/Windows before-after audit scripts
- DNS, gateway ping, public ping, route, proxy/VPN/tunnel checks
- Linux BBR and BBR+FQ diagnose/plan/apply/restore helpers
- Explicit approval before sudo or route-affecting changes
- Installs in Codex, Claude Code, or any Agent Skills-compatible client

Repo: https://github.com/6Kmfi6HP/network-optimizer-skill

I would especially like feedback on the Linux BBR/FQ guardrails and whether the safety contract is strict enough for remote VPS use.
```

## Public Channels

Already executed:

- GitHub repo metadata: description, homepage, and discoverability topics.
- GitHub Discussions launch announcement.
- PR to `ComposioHQ/awesome-codex-skills`.
- PR to `ComposioHQ/awesome-claude-skills`.

Good next channels that require a signed-in account or manual review:

- Skillery: https://skillery.dev/
- AgentSkills marketplace: https://agentskills.to/
- Hacker News Show HN: https://news.ycombinator.com/show
- Reddit communities such as r/ClaudeCode, r/Codex, r/selfhosted, r/linuxadmin, or r/VPS when the post fits each community's rules.
- LinkedIn/X personal account using the post above.

## Positioning Notes

Avoid promising speed miracles. The strongest claim is safety and repeatability:

- "before/after evidence"
- "minimal reversible changes"
- "BBR/FQ with backups and restore"
- "agent guardrails for remote/network-risky operations"

The project is more credible when framed as an operator workflow, not a one-click accelerator.
