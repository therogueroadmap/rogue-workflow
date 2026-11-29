# Running the workflow in GitHub Copilot CLI

Resolve skill handoffs within the rogue-workflow plugin. Use the installed
custom agents implementer, reviewer and fix-agent for the corresponding
roles. Include the Markdown body of `../../agents/<role>.md` (relative to
the active skill directory) and the requested task template in each dispatch.
For a reviewer, supply the review package and its diff as readable files.
Use the CLI's available model and tools for the role. The model and tool
names in the shared templates refer to Claude Code.

Keep the target repository as the shell working directory and invoke the
installed skill's Bash helpers by absolute path. If the session cannot
dispatch subagents, report the blocked step before starting implementation.
