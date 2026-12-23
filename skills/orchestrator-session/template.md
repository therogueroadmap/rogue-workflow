# Orchestrator templates

Three main pieces: the startup prompt (fixed, pasted unchanged on every relaunch), the live state skeleton and the decisions skeleton. Save the prompt as `docs/.../ORCHESTRATOR-<topic>.md`; the state and the decisions, next to the plan.

---

## 1. Startup prompt

````markdown
<!-- Paste in a new session or after /clear. It does not change between relaunches: what changes lives in the state. -->

Use the `rogue-workflow:orchestrator-session` skill. You are the coordinator: you decide, dispatch, verify and update the state. You do not read code or full logs.

## Goal
<1-3 lines: ticket, plan or wave and expected result>

Initial mode: interactive | autonomous   <!-- empty = interactive -->

## Read first (only this, in order)
1. `<path>/STATE-<topic>.md` — live state (measure its size; if it exceeds 5,000 characters, rotate before continuing).
2. `<path>/<plan>.md` — only the Dependency Map and the task of the next step.
3. `<path>/DECISIONS-<topic>.md` — only the section the step asks for.
The history `<path>/STATE-<topic>-HISTORY.md` is read only if the next step requires it.

## First action
- In interactive mode: reply with the state table and the "Next step". Do not dispatch anything before that.
- In autonomous mode: show the state table and start.

## Repos and verification
| Repo | Path | Branch | Verification (filtered) |
|---|---|---|---|
| <name> | <path> | <branch> | `<command>` → check exit code |

## Step map
| Step | What | Class | Type | Repo | Plan |
|---|---|---|---|---|---|
| S0 | <…> | <plan, level N, review, certification> | auto | <name> | <source plan path or —> |
| S1 | <…> | <…> | gate:product | <…> | <…> |

Types: `auto`, `gate:external`, `gate:product`, `gate:deliverable`, `wait:external`.

## Decisions up front
Data and decisions already known (branches, Jira keys, paths, budget):
- <data or decision> — <date>
- driver cost cap (optional): no cap by default. Ask once, unless `DECISIONS-<topic>.md` already records it; record there the figure, or "no cap" if the user gives none

In autonomous mode, the session asks for whatever is missing in a single `AskUserQuestion` before the first `auto` step.

## PO decisions (current)
They live in `<path>/DECISIONS-<topic>.md`. Read only the section the step asks for; every new decision is recorded there, not in this prompt.

## Gates
- The map's `gate:*` steps (merge, push, PR, deploy, Jira transition, product decision, deliverable, …).
- Contract change: ask before continuing.

## Prohibitions (copied into every subagent prompt)
- <no merging, no deploying, no push without authorization, do not touch <path>, …>
- Subagents: never push, PR, merge, deploy or write to Jira; if the step requires it, they return the gate in their report.
- The plan the driver runs must contain these prohibitions, because its sessions only read the plan.

## Launch in autonomous mode
Paste this line as the only message (replace `<path>` and `<topic>`):

```text
/goal every step in the map of <path>/STATE-<topic>.md is done or discarded by the user, or the last message ends with `Blocked: user —` after asking with AskUserQuestion; follow <path>/ORCHESTRATOR-<topic>.md with the rogue-workflow:orchestrator-session skill
```

Paste it as the only message; do not write anything during the run; answer only inside the dialogs. After a `/clear`, paste it again. If the session stops with `Blocked: user — <what is missing>` (an action only you can take inside the session, such as `/mcp` or `/login`), take it and paste this line again.

## Dispatch and cuts
As in `rogue-workflow:orchestrator-session` (typed dispatch, `claude`+opus exception, SendMessage only for corrections, state updated in the same turn). Interactive mode only: `/clear` + this prompt when a level closes or when the `rogue-workflow:context-phase-cuts` threshold is reached, and ask me driver or `subagent-driven-development` before each plan. In autonomous mode there is no question; the rule "one or two pending levels: subagent per level; three or more: driver" applies.
````

---

## 2. Live state skeleton (`STATE-<topic>.md`, ≤ 5,000 characters)

One line per step (status and SHA). Detail that stops being current goes to the history.

````markdown
# State — <topic>

Updated: <ISO date>. History: `STATE-<topic>-HISTORY.md`.
Current mode: <interactive|autonomous>

## Next step
<Overwritten on every update. One concrete instruction: what to dispatch, with what input, what to verify.>

## Steps
| Step | Type | Status | SHA |
|---|---|---|---|
| S0 | auto | done | <hash> |
| S1 | gate:product | in progress | |

## Open blocks
- <block> — <what is missing, from whom>

## Running drivers
| Repo | PID | Plan folder |
|---|---|---|
| <name> | <pid> | <path> |

## Pointers
- Plan: `<path>`
- Decisions: `DECISIONS-<topic>.md`
- Checkpoint: `docs/superpowers/plans/.controller-state.json`
- Driver (if any): `.driver-status.json`
````

## 3. History skeleton (`STATE-<topic>-HISTORY.md`)

Always created together with the live state and `DECISIONS-<topic>.md`, even if it starts with no moved content: the prompt and the state reference it.

````markdown
# History — <topic>

## Moved from the live state
<Appended at the end of this section: paragraphs no longer current, "Closing of …", execution log. Dated.>
````

## 4. Decisions skeleton (`DECISIONS-<topic>.md`)

One section per topic or step and one line per PO decision. Written on deciding.

````markdown
# Decisions — <topic>

## <topic or step>
- <id> — <decision> — <date>
````
