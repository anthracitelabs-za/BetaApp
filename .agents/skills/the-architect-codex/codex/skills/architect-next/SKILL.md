---
name: architect-next
description: "Resume an approved Architect bundle; select the first unblocked task, show criteria and verify commands, or handle the existing list/task/start/done flags; reanuda la construcción."
---

# architect-next

1. Resolve RESOURCE_ROOT from this skill's actual file path (the parent of `codex/`); do not use the current project directory as the plugin root. Read `RESOURCE_ROOT/codex/COMPATIBILITY.md` first and apply it throughout this workflow, including to every delegated agent.
2. Read the complete upstream `commands/architect-next.md` at RESOURCE_ROOT. Treat its Claude-only metadata and tool/path references according to the compatibility contract. Follow its instructions and referenced phase, knowledge and template files; do not summarize or replace the workflow.
3. Use the user's arguments and language. Preserve the upstream gates, output contract, and mode-specific behavior. Do not begin implementation merely by selecting a task.
