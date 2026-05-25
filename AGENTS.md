# Agent Instructions

This repository packages a reusable Agent Skill and plugin manifests.

- Keep `skills/network-optimizer-skill/SKILL.md` compatible with the Agent Skills standard.
- Keep Codex distribution metadata in `.codex-plugin/plugin.json` and `.agents/plugins/marketplace.json`.
- Keep Claude Code distribution metadata in `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`.
- Do not run network-changing commands while developing this repo. The bundled audit scripts are diagnostic by default.
- Linux BBR/FQ changes require explicit user approval and root privileges; never run the apply mode as a validation shortcut.
- Cap unknown or large command output with `2>&1 | head -c 4000`.
