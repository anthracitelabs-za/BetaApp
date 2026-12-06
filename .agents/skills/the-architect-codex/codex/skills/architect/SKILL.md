---
name: architect
description: "Design a complete software architecture and validated blueprint for a fresh Codex session; use for design my app, architect this, spec my project, plan an MVP, or diseña mi app, arquitectura de mi proyecto, hazme un blueprint. Does not implement application code."
---

# architect

1. Resolve RESOURCE_ROOT from this skill's actual file path (the parent of `codex/`); do not use the current project directory as the plugin root. Read `RESOURCE_ROOT/codex/COMPATIBILITY.md` first and apply it throughout this workflow, including to every delegated agent.
2. Read the complete upstream `skills/architect/SKILL.md` at RESOURCE_ROOT. Also read commands/architect.md for the full command contract; the original architect skill remains the interview state machine. Treat its Claude-only metadata and tool/path references according to the compatibility contract. Follow its instructions and referenced phase, knowledge and template files; do not summarize or replace the workflow.
3. Use the user's arguments and language. Preserve the upstream gates, output contract, and mode-specific behavior.
