# The Architect for Codex

A minimal Codex compatibility port of [Hainrixz/the-architect](https://github.com/Hainrixz/the-architect), preserving the original MIT-licensed architecture workflows, knowledge base and blueprint/task contracts.

## Codex installation / Instalación en Codex

Requires a current Codex client. No additional runtime, MCP server, Exa or Context7 is required.

**Clone mode (no plugin install needed):**

```bash
git clone https://github.com/anthracitelabs-za/the-architect-codex.git
cd the-architect-codex
codex
```

Ask Codex to act as The Architect, or to use the desired workflow (for example, "Run architect-quick for a reservations SaaS"). The root AGENTS.md routes the request to the native skill. Trust the repository only after inspecting its instructions.

**Plugin mode:** from a checked-out repository, run `codex plugin marketplace add .`, restart the ChatGPT desktop app, select the **The Architect for Codex** marketplace in Plugins, and install the plugin. Start a new Codex session in your target project and select a skill from the skill picker (CLI: `$architect`). Plugin support varies by client; clone mode is the fallback. Do not use Claude's /plugin commands.

| Codex skill | Original workflow |
| --- | --- |
| `$architect` | Full interview and blueprint |
| `$architect-quick` | Three-question interview |
| `$architect-brownfield` | Existing repository changes |
| `$architect-next` | Resume the task graph |
| `$architect-refresh` | Reverify dependency pins |
| `$architect-audit` | Blueprint audit |

The three native role definitions live in `.codex/agents/` and are available in a trusted clone. For use outside the clone, optionally copy them into `~/.codex/agents/` after checking for name collisions, or use the built-in subagent/main-thread fallback. No permissions are automatically granted. Exa and Context7 are optional research sources; live registries remain authoritative.

Codex emits a complete canonical AGENTS.md instead of the upstream Claude-specific workspace configuration, with native skills and scoped instructions when needed. All remaining 20-section blueprint, EARS, tasks.json, verification and checkpoint requirements are retained. See [the compatibility contract](codex/COMPATIBILITY.md).

Original project by Enrique Rocha (@soyenriquerocha), distributed under the [MIT License](LICENSE). See [NOTICE](NOTICE) for attribution and the [standalone repository](https://github.com/anthracitelabs-za/the-architect-codex) for its release and contribution documentation.
