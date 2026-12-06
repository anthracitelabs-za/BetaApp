# Codex compatibility contract

Read this before executing any upstream Architect workflow, and pass its absolute path and the resource root to every delegated agent. This file takes precedence over upstream **host-specific integration instructions only**; all discovery, confirmation, version provenance, EARS criteria, build order, checkpoint, validation and smoke-test requirements remain authoritative.

## Resolve the two roots

- RESOURCE_ROOT is the installed plugin or repository root, containing `knowledge/`, `questions/`, `templates/`, `agents/` and `commands/`. In plugin mode derive it from the absolute path of the invoked SKILL.md: ascend from `codex/skills/<name>/SKILL.md` to the plugin root. In clone mode use the repository root. Check these directories exist before proceeding; if not, report the missing resource instead of guessing.
- TARGET_ROOT is the user's current project directory, or a different target explicitly chosen by the user. Resolve it once and use absolute paths when passing work to agents. Keep `blueprints/` relative to that working directory, never RESOURCE_ROOT in installed-plugin mode. Verify commands run from the project root, except upstream isolated scratch smoke tests.
- Interpret every upstream `${CLAUDE_PLUGIN_ROOT}/` prefix and bare internal resource path relative to RESOURCE_ROOT. This is a convention for interpreting references, not an environment variable that Codex supplies.

## Host translation

| Upstream reference | Codex behavior |
| --- | --- |
| Claude Code / fresh Claude builder | Codex / fresh Codex builder |
| /architect, /architect-quick, /architect-brownfield, /architect-next, /architect-refresh, /architect-audit | $architect, $architect-quick, $architect-brownfield, $architect-next, $architect-refresh, $architect-audit; choose the installed plugin skill using the skill picker if necessary |
| Read, Glob, Grep | Read files with available filesystem or shell tools; use rg/find as appropriate |
| Write, Edit | Codex file edits in the approved workspace |
| Bash | Codex shell, within its sandbox and approval policy |
| AskUserQuestion | Ask the user in the interactive conversation; keep the original question limit and confirmation gate |
| Agent / Task / run_in_background | Spawn a Codex subagent with the corresponding role and wait for its result before dependent steps; no invented Claude tool names |
| WebSearch, WebFetch | Available Codex search/fetch, permitted registry requests, Exa or Context7 if connected |
| allowed-tools, disallowed-tools, omitClaudeMd, model: sonnet/opus | Do not apply Claude frontmatter as Codex configuration; retain the role's behavioral limits and inherit Codex session model and permissions |

Treat upstream Markdown YAML as reference metadata, not native tool grants. Where the upstream role prohibits Bash, Codex may still use read-only shell commands strictly for file inspection (such as cat, sed, rg, or find), because local file reads can require the shell. Do not execute project scripts, install packages or run build/verify commands in those roles. The optional specialist TOMLs in `.codex/agents/` are discovered in a trusted clone or can be copied to user-level agents. For plugin-only installs where custom roles are not discovered, use an available generic subagent and instruct it to read this contract and the full corresponding `agents/<role>.md` before acting. If delegation is unavailable, use the original documented main-thread fallback; explicitly disclose the loss of an independent audit. Do not reduce the audit or verification standard.

Exa and Context7 are optional; use them for discovery and documentation when present. Exact package versions, exports and peer dependencies must still come from authoritative live registries or published artifacts. If access is blocked, use the upstream UNVERIFIED status and report the blocker. Never bypass sandbox/network restrictions or request broad permissions.

## Native builder output (both emission modes)

Preserve all 20 blueprint sections and section numbers. Preserve `tasks.json` fields and statuses, epic structure, the 12-step bundle threshold, acceptance criteria and verify commands unchanged. The following mappings apply to the blueprint, generated tree, all writer/validator checks, smoke tests, refresh and handoff.

| Upstream workspace/Section 19 requirement | Codex output |
| --- | --- |
| §19.1 full CLAUDE.md | Full canonical AGENTS.md using the upstream claude-md-template.md and its project instructions, not the short companion stub |
| §19.2 AGENTS.md companion | State that the canonical AGENTS.md from §19.1 is the Codex entry point; do not generate a second conflicting stub |
| §19.3 .claude/settings.json and allowlist | Document all §9 and §20.1 commands in the section as a command/approval inventory; verify every command is present. Explain Codex's inherited sandbox/approval policy; omit config.toml unless the project actually needs a supported setting. Never auto-approve arbitrary shell commands or change the user's global settings |
| §19.4 .claude/skills/<name>/SKILL.md | .agents/skills/<name>/SKILL.md with valid name and description; no Claude slash command scaffolding |
| §19.5 .claude/rules/*.md with paths: globs | Directory-scoped AGENTS.md where scope matches; otherwise put the scoped instruction in the root AGENTS.md with the relevant paths explicitly named |
| §19.6 real verify-critical files | Unchanged; emit actual files at their intended target-relative paths before any gate that needs them |

In bundles emit workspace/AGENTS.md, optional native skills and scoped instructions, any genuinely needed project-local Codex config, and all verify-critical files. In single-file mode embed these in Section 19 and do not emit tasks.json or epics. Do not emit CLAUDE.md or .claude/ artifacts for a new Codex-only blueprint. For brownfield, preserve existing agent instructions and merge additions into existing AGENTS.md and relevant scoped files; never overwrite existing user config. Older upstream blueprints can still be audited against their original artifact layout; don't silently convert them.

When the upstream writer or validator references a Claude-specific artifact, apply the same substantive check to its Codex equivalent above. In particular compare the §19.3 inventory against every verify and final gate command, check canonical AGENTS.md completeness, validate scoped instruction paths and skill discovery, and reconcile every shared path/value across the narrative, tasks, epics, and actual emitted workspace. Do not report an absent Claude-only artifact as a defect in a Codex-native bundle; do report a missing mapped artifact or equivalent check. The other validator sweeps are unchanged. Report which format was audited.

Do not promise that permissions are granted by a generated file. Verification may require user approval or network access. Report blocked checks accurately; never label them passed. Preserve checkpoint intent, but do not automatically use destructive reset or stage unrelated user changes. Review generated install/verify commands and obey the user's actual permissions before running them.

## Companion skills and handoff

The upstream skills registry is a source of optional recommendations, not a guarantee of Codex availability. Use a companion skill only if installed and supported; otherwise use its documented fallback. Section 18 must use verified Codex-compatible install instructions, or name the fallback and mark the skill unavailable. Do not tell a Codex user to run Claude-specific plugin commands. No companion skill is mandatory.

Report progress during generation as meaningful stages finish; retain the upstream approval gate, independent validation (or explicit self-run fallback), isolated smoke tests and honest failure handling. Do not present generation estimates as guaranteed.

Handoff: identify the exact blueprint path, whether all gates passed, and any blocked verification. In a fresh Codex session at TARGET_ROOT, read the blueprint and apply workspace/ only after reviewing existing files and merging instructions; for a bundle invoke $architect-next. That skill selects/briefs one task; it does not automatically build the application. Do not add a builder or change the original resume protocol.
