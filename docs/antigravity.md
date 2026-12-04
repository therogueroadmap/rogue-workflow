# Running the workflow in Antigravity

Resolve skill handoffs (`rogue-workflow:brainstorming`, `rogue-workflow:writing-plans`, `rogue-workflow:subagent-driven-development`) to the named skills in this plugin.

## Subagent dispatch

The `tools` and `model` frontmatter fields in `agents/<role>.md` are Claude Code settings; apply each role file's Markdown body instead.

1. Once per conversation, register the three role subagents with `define_subagent` using the Markdown body (after the YAML frontmatter) of `../../agents/<role>.md` relative to the active `SKILL.md` directory (or `../../../agents/<role>.md` from `references/`):
   - `rogue-workflow-implementer` (from `agents/implementer.md`): `EnableWriteTools: true`, `EnableSubagentTools: false`
   - `rogue-workflow-fix-agent` (from `agents/fix-agent.md`): `EnableWriteTools: true`, `EnableSubagentTools: false`
   - `rogue-workflow-reviewer` (from `agents/reviewer.md`): `EnableWriteTools: false`, `EnableSubagentTools: false`
2. Use Antigravity's built-in `research` subagent for `Explore` lookups.
3. Dispatch tasks with `invoke_subagent` using `Workspace: "inherit"` so parallel tasks in a dependency level edit their disjoint files in the active working tree without creating worktrees, leaving commits to the controller.
4. Map `SKILL.md` model tiers to `invoke_subagent`'s `Model` parameter:
   - `haiku` (fix rounds 1–2) → `"flash_lite"`
   - `sonnet` (default implementer, reviewer, builder check) → `"inherit"` (or `"flash"` for mechanical tasks)
   - `opus` (open design decisions, architectural changes, final whole-branch review) → `"pro"` (or `"inherit"`)
5. Dispatch all tasks or reviewers in the current dependency level together, then end your turn once local bookkeeping is complete — Antigravity wakes the controller automatically when subagent results arrive; never poll in a loop.
6. If `define_subagent` or `invoke_subagent` is unavailable in the session, stop and report the blocked step before starting implementation.

## Bundled scripts

Keep the target repository as the working directory and run the active skill's bundled Bash helpers (`scripts/sdd-workspace`, `scripts/task-brief`, `scripts/review-package`, `scripts/sdd-repo`) by absolute path. On Windows, if `bash` resolves to the WindowsApps WSL stub or fails inside a sandboxed shell, invoke Git Bash explicitly (for example `"C:\Program Files\Git\bin\bash.exe"`) outside the sandbox when required.
