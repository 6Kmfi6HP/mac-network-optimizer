# Agent Instructions

This repository packages a reusable Agent Skill and plugin manifests.

- Keep `skills/mac-network-optimizer/SKILL.md` compatible with the Agent Skills standard.
- Keep Codex distribution metadata in `.codex-plugin/plugin.json` and `.agents/plugins/marketplace.json`.
- Keep Claude Code distribution metadata in `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`.
- Do not run network-changing commands while developing this repo. The bundled scripts are diagnostic unless a user explicitly asks to use the skill on a Mac.
- Cap unknown or large command output with `2>&1 | head -c 4000`.
