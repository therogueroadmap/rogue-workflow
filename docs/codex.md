# Running the workflow in Codex

**Codex CLI.** Resolve handoffs to the named skill in this plugin. For a
delegated check or task, start a fresh subagent with the task prompt and
the instructions from `../../agents/<role>.md` relative to the active SKILL.md directory.
Use a read-only explorer for the reviewer and a worker for implementation
and fixes. The role file's Markdown body applies; its tools and model
frontmatter are Claude settings. Use the available Codex tools and models.
Run bundled scripts by absolute path with the target repository as the
working directory. If delegation is unavailable, report the blocked step.
