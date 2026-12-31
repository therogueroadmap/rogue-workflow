# rogue-workflow

A development workflow that I use in my own projects: idea, plan, and execution with subagents running in parallel by dependency level.

It is built on [superpowers](https://github.com/obra/superpowers) by Jesse Vincent. Superpowers runs one implementer at a time. I wanted plans that declare their dependencies, so independent tasks can run together. The full credit and license are in [NOTICE](NOTICE), and each derived skill lists its changes in its header.

[Watch the short video (in Spanish)](https://www.youtube.com/watch?v=OeApOZzII3E).

## Skills

| Skill | What it adds to the superpowers original |
|---|---|
| `brainstorming` | Checks for prior specs and plans. Leaves the commit to you. Asks for technical content in software specs |
| `writing-plans` | Dependency map with levels, and a verifier that checks every assumed symbol against the code |
| `subagent-driven-development` | Parallel execution by level, one commit per task made by the controller, and a checkpoint on disk |
| `orchestrator-session` | Claude Code only. Runs a session that coordinates subagents across several steps or levels, interactive or autonomous with `/goal` |
| `context-phase-cuts` | Claude Code only. Recommends where to cut context between phases (`/compact`, `/clear`, `/handoff`) and which model fits the work |
| `handoff` | Claude Code only. Derived from [mattpocock/skills](https://github.com/mattpocock/skills). Writes a handoff document inside the project for a fresh session, or with `--prompt` prints a short continuation prompt in the chat |

## Install

From the [The Rogue Roadmap catalog](https://github.com/therogueroadmap/marketplace):

```text
/plugin marketplace add therogueroadmap/marketplace
/plugin install rogue-workflow@therogueroadmap
```

### Codex CLI

From the root of this checkout, register the local marketplace and install the plugin:

```sh
codex plugin marketplace add .
codex plugin add rogue-workflow@rogue-workflow-local
```

Open a new Codex session in the project you want to work on. Ask it to
“Use the rogue-workflow brainstorming skill to design this change” or, for
an existing plan, “Use rogue-workflow subagent-driven-development and
delegate the plan tasks and reviews to subagents.” The execution phase
requires a session with subagent tools, Bash and Git.

## Using it next to superpowers

You do not need superpowers installed. If you have both, three skills overlap: `brainstorming`, `writing-plans` and `subagent-driven-development`. Each plugin registers its own, prefixed with its plugin name, so they never collide. What I saw when testing both together: if you name the skill, the one you named runs. If you do not, `superpowers:brainstorming` won in my test. Superpowers injects its own skill index at session start, which names only its own skills, and `brainstorming` has the same description in both plugins.

Ways to pick:

- Name it with the qualified form: `/rogue-workflow:brainstorming`, `/rogue-workflow:writing-plans`, `/rogue-workflow:subagent-driven-development`.
- For requests without a name, add a line to your project or user `CLAUDE.md`, for example "For brainstorming, plans and plan execution use the `rogue-workflow:*` skills."

The workflow keeps itself together: `rogue-workflow:brainstorming` hands off to `rogue-workflow:writing-plans`, which hands off to `rogue-workflow:subagent-driven-development`. A chain that starts in superpowers continues in superpowers.

## GitHub Copilot CLI

From your target repository, start Copilot with the absolute path to this
plugin checkout: `copilot --plugin-dir "/path/to/rogue-workflow"`. Use `/skills list` to check for
the three workflow skills and `/agent` to inspect the loaded agents.

Ask Copilot to use the rogue-workflow brainstorming skill to design a
change, or ask it to execute an existing plan with the rogue-workflow
subagent-driven-development skill. Plan execution needs subagent dispatch,
Bash and Git.

## Antigravity

To install the plugin globally from this checkout, copy or link the repository into `~/.gemini/config/plugins/rogue-workflow` (or add its parent directory with `"include_only": ["rogue-workflow"]` in `~/.gemini/config/plugins.json`). For skills-only discovery inside a single project, point `.agents/skills.json` at the checkout's `skills` directory.

Once loaded, ask Antigravity to use `brainstorming`, `writing-plans`, or `subagent-driven-development` (the plugin reads [the Antigravity dispatch guide](docs/antigravity.md) to register and dispatch the role subagents). Plan execution requires subagent dispatch, `bash` (Git Bash on Windows), and `git`.

## Commits

Starting a plan execution authorizes local commits. The workflow never pushes or merges on its own.

## Requirements

- A supported client (see the setup instructions above).
- `bash` for the execution scripts (Git Bash on Windows).
- `git`, which the scripts call to inspect and commit the repository.
- `node` for the optional visual companion in `brainstorming`.
- Claude Code for `orchestrator-session`, `context-phase-cuts` and `handoff`; they use `/goal`, `AskUserQuestion`, `/clear`, `/handoff` and `Monitor`.

## Recommended setup

For `orchestrator-session` with plans of three or more levels, install `multisession-dev-plugin`, which provides the long-plan driver:

```text
/plugin install multisession-dev-plugin@therogueroadmap
```

Its driver scripts are PowerShell 7. Without it, the orchestrator runs one subagent per level.

## Status

Version 0.3.3. I use it in all my development work.
