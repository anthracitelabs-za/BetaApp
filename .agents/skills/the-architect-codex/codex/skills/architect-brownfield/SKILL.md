---
name: architect-brownfield
description: "Map an existing repository and design a feature, refactor, integration or migration blueprint without rewriting unrelated code; diseña cambios en un repositorio existente."
---

# architect-brownfield

1. Resolve RESOURCE_ROOT from this skill's actual file path (the parent of `codex/`); do not use the current project directory as the plugin root. Read `RESOURCE_ROOT/codex/COMPATIBILITY.md` first and apply it throughout this workflow, including to every delegated agent.
2. Read the complete upstream `commands/architect-brownfield.md` at RESOURCE_ROOT. Treat its Claude-only metadata and tool/path references according to the compatibility contract. Follow its instructions and referenced phase, knowledge and template files; do not summarize or replace the workflow.
3. Use the user's arguments and language. Preserve the upstream gates, output contract, and mode-specific behavior.
