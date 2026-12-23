# Changelog

## [Unreleased]

## [0.3.3] - 2026-12-23

### Fixed
- `orchestrator-session`: the driver cost cap is explicitly optional. The session asks for it once; without a figure it records "no cap" and launches, instead of leaving the cap pending or holding the launch for it.

## [0.3.2] - 2026-12-06

### Fixed
- `writing-plans`: the Dependency Map's `Level` column is always the last one, even when the request lists the columns in another order. The multi-session driver reads the level from the last column and rejected a plan written with `Level` third of four.

## [0.3.1] - 2026-12-05

### Changed
- `handoff` prompt mode: the prompt is now shown under a bold label as a block quote in italic inline code, with nothing after it, so it stands out from the rest of the output.

## [0.3.0] - 2026-12-05

### Added
- `handoff`: prompt mode (`--prompt` or `--corto`, or an argument that asks only for a prompt). It prints a short continuation prompt in the chat instead of writing a document. Without the flag it keeps writing the document.

## [0.2.0] - 2026-12-04

### Added
- Plugin icon (`.claude-plugin/icon.png`).
- `orchestrator-session` skill (Claude Code only): runs a session that coordinates subagents across steps or levels, interactive or autonomous.
- `context-phase-cuts` skill (Claude Code only): recommends context cuts between phases and the model that fits the work.
- `handoff` skill (Claude Code only), derived from mattpocock/skills (MIT): writes a handoff document inside the project.

### Security
- Brainstorm companion: the bootstrap page embeds the server token instead of the key read from the request, and escapes `<` in it.

## [0.1.0] - 2026-11-14

### Added
- `brainstorming`, `writing-plans` and `subagent-driven-development`, derived from superpowers 7.0.2.
- `implementer`, `reviewer` and `fix-agent` agents.
- README: `git` listed as a requirement, and a section on using the plugin next to superpowers.
