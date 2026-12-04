---
name: context-phase-cuts
description: Use when closing a phase (brainstorming, plan, execution level), when a session grows past ~150k tokens with pending work, when switching task or repo, or when deciding whether orchestration or mechanical work needs the session model.
---

# Context cuts between phases

Cost per turn grows with accumulated context. Cutting between phases is the biggest saving available. This skill recommends the cut; it does not run it or write the handoff. Claude Code only: it relies on `/compact`, `/clear`, `/handoff` and `/model`.

## Phase rule

- **Brainstorming + plan** go together in one session. The plan with its Dependency Map is the handoff.
- **Execution** goes in a clean session, reading the plan from the file.
- Do not chain all three phases in one session, except for single-file tasks.

## Which cut to apply

| Situation | Action |
|---|---|
| Closing an intermediate phase | `/compact` |
| Switching task or repo | `/clear` |
| Session passes ~150k with work pending | `/handoff` and continue in a new session |
| Subagent run with several levels | Cut when a level finishes, using the checkpoint of `rogue-workflow:subagent-driven-development` |
| Orchestrator session (coordinates subagents step by step) | `rogue-workflow:orchestrator-session` defines the cut; in autonomous mode there is no per-level cut |

Before cutting, confirm the important state is in a file (spec, plan, ADR), not only in the conversation. `/handoff` (the `rogue-workflow:handoff` skill) is manual: ask the user to run it, do not invoke it yourself.

## Session model

Use the session model for orchestration: planning, refactors, brainstorming, multi-step reasoning. For mechanical work (status dashboards, simple edits, format conversions, searches with a known pattern) recommend Sonnet via `/model`, unless the task needs more reasoning.

## Out of scope

- Model per subagent and `.controller-state.json`: defined by `rogue-workflow:subagent-driven-development`.
- Writing the handoff document: the `rogue-workflow:handoff` skill.

## Common mistakes

- Cutting with the plan only in the conversation: it is lost. Save it first.
- Suggesting cuts on a single-file task: the cost of the cut exceeds the saving.
