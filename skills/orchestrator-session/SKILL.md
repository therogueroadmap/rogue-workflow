---
name: orchestrator-session
description: Use when a session coordinates subagents across several steps or levels - when launching or resuming an orchestrator session, when launching it in autonomous mode with /goal or switching from interactive to autonomous, when writing or reviewing its startup prompt (LAUNCH-*, CONTINUE-ORCHESTRATOR-*, HANDOFF-*-orchestrator), when choosing between plan-session-driver.ps1 and interactive orchestration, or when the orchestrator's live state file exceeds 5k characters. Not for running the levels of a plan (rogue-workflow:subagent-driven-development), choosing a cut in a session without subagents (rogue-workflow:context-phase-cuts), or headless child sessions of the driver.
---

# Orchestrator Session

The coordinator decides, dispatches, verifies and updates the state. It does not read code, diffs or full logs: subagents do that, with a bounded report. The live state on file is the handoff; in interactive mode the session is relaunched with `/clear` + the same startup prompt (in autonomous mode, see "Autonomous mode").

## When it does not apply (check this first)

If the request fits in a single invocation of `rogue-workflow:subagent-driven-development` (one level, or a short plan with no planned cuts) and there is no orchestrator prompt and no previous `STATE-*.md`, this skill does not apply: use `rogue-workflow:subagent-driven-development` directly and do not create a live state, a history or a startup prompt. It does not apply to child sessions of the driver either.

It applies when the work spans several sessions (planned cuts), when there is an orchestrator prompt or a live state to resume, or when you are asked to write one.

## Sources this skill does not repeat

| Topic | Single source |
|---|---|
| Dispatch table, models, `.controller-state.json`, subagent preamble and report format | `rogue-workflow:subagent-driven-development` |
| Cut type and token threshold | `rogue-workflow:context-phase-cuts` |
| Handoff document when switching topic or repo | `rogue-workflow:handoff` |
| Project conventions | the project's `CLAUDE.md` |
| Preparing, launching, watching, stops and closing of the driver | `driver.md` |

Startup prompt template and live state skeleton: `template.md` (in this folder).

## Mode

Resolution: if the startup message is this topic's `/goal` line, autonomous (write `Current mode: autonomous` in the state); otherwise, the state's `Current mode: interactive` or `Current mode: autonomous`; if missing, the prompt's `Initial mode: interactive | autonomous`; otherwise, interactive.

Each step of the map (columns `Step | What | Class | Type | Repo | Plan`) has a closed type:

| Type | Meaning |
|---|---|
| `auto` | The session executes, verifies, updates the state and continues |
| `gate:external` | Push, PR, merge, deploy, Jira, production, spending |
| `gate:product` | Scope, design, risk acceptance |
| `gate:deliverable` | Approval of a spec, or of a plan that does not derive from an approved spec |
| `wait:external` | CI, app store, third party |

The prompt's author classifies. Steps are not reclassified during execution: an `auto` step that touches something external or product-related is treated as a gate.

## Startup (every session, also after `/clear`)

1. Read only what the prompt's "Read first" lists. From `DECISIONS-<topic>.md`, only the section the step asks for. The history (`STATE-<topic>-HISTORY.md`) is not read unless the next step requires it.
2. Measure the live state: `(Get-Item STATE-<topic>.md).Length` or `wc -c`. If it exceeds **5,000 characters**, rotate it (see "Live state") before any other action.
3. If the state does not exist, create it from the skeleton in `template.md`.
4. Read the mode (see "Mode") and follow that mode's rules.
5. With running drivers: in autonomous mode, re-arm the watch (if the driver died with the session, relaunch from the checkpoint); in interactive mode, run `scripts/driver-watch.ps1 -Once` and summarize. On `DONE`, close with `scripts/driver-close.ps1`.
6. In interactive mode, first reply: state table (step, result, pending) + "Next step". Nothing else.

## Per-step loop

1. **Decide** the step from the step map and the "Next step".
2. **Dispatch** (rules below). Several independent subagents go in a single message; wait for the notification, no polling.
3. **Verify** with the repo's verification command, filtered (`python -I` or the last N lines). Check the exit code; never `cmd | tail && git commit`.
4. **Update the state in the same turn.** Never end a turn with the state out of date.
5. **Evaluate the cut** in interactive mode (see "Cuts").
6. **Stop** if the next step is a `gate:*` or if there is a contract change. CRITICAL findings follow the `rogue-workflow` fix loop, which only escalates on a contract change or on exhausted rounds with no clear path.

## Dispatch

- Every dispatch carries an explicit `subagent_type`, per the table in `rogue-workflow:subagent-driven-development`. To read or locate: `Explore`, with a level ("medium"/"very thorough") and an explicit report cap (≤ 30 lines or a table ≤ 60 rows).
- **Only exception:** whoever needs Skill + Write on Opus (plan or document writer, step subagent in autonomous mode) goes with `subagent_type: "claude"` and `model: "opus"`. `general-purpose` is not used.
- **New subagent per task**, self-contained prompt. Do not reuse subagents with SendMessage across tasks (measured: 4.9× cache read).
- **SendMessage only for corrections**: returning the reviewer's findings to the same writer, so the coordinator does not open the document.
- Subagent prompt with 7 fields: Goal · Context · Read · Do / Do not touch · Done when · Report (≤ 15 lines) · Language (the user's language; subagents and headless sessions do not inherit output styles).
- Copy the project's prohibitions into every subagent prompt.
- In parallel levels the implementers do not touch git: the coordinator commits per task with `git commit -- <paths>`, after verifying.
- Every use of `rogue-workflow:subagent-driven-development` from the orchestrator, direct or through a subagent, carries "run only level N; then stop and report" (its fix loop sets the cap on fix rounds). Without that instruction it runs every level in one session.

## Live state

| File | Content | Read | Written |
|---|---|---|---|
| `STATE-<topic>.md` (live, ≤ 5,000 characters) | Sections below | Every startup | In the same turn: every update, when launching a driver, on finishing and on answering a gate |
| `DECISIONS-<topic>.md` | One line per PO decision | Only the section the step asks for | On deciding |
| Driver files | Progress per level and task | When watching or resuming | Only the driver |
| `STATE-<topic>-HISTORY.md` | Whatever stops being current | Exceptionally | On rotating |

- Besides `Current mode`, the live state contains: `Next step` · `Steps` (`Step | Type | Status | SHA`) · `Open blocks` · `Running drivers` (`Repo | PID | Plan folder`) · `Pointers` (plan, checkpoint, commits). Nothing else.
- **"Next step" is overwritten**, not accumulated.
- On every update, move to the history (at the end of its first section): the paragraph that stops being current, the "Closing of …" sections and the execution log.
- When a plan closes, archive `.controller-state.json` as `.controller-state.<plan>.done.json`.

## Cuts

The table applies in interactive mode (with a driver, the session ends). In autonomous mode with a driver running there is no `/clear` and no session close; the threshold cut waits until none is left.

| Signal | Action |
|---|---|
| End of a level or of a map step | Update state → ask for `/clear` + same prompt |
| Context reaches the `rogue-workflow:context-phase-cuts` threshold | Same |
| Topic or repo change | `/handoff` (skill `rogue-workflow:handoff`) |

The user performs the cuts. Before asking for one, confirm the state is on file and say so. Do not write a new `CONTINUE-*` or handoff per cut: the startup prompt does not change.

**Switching to autonomous.** The end-of-phase cut message adds one line (not a stop): "To continue in autonomous mode: `/clear` and paste the `/goal` line from `ORCHESTRATOR-<topic>.md`". If the user asks earlier, write `Current mode: autonomous`, check the map's types and the prompt's `/goal` line (if missing, add it) and ask for the cut.

**Old maps** (column "Approval stop: yes/no"): in interactive mode, "yes" is a stop. To switch to autonomous, propose the conversion (no → `auto`; each "yes" → its `gate:*`) and confirm it with the user when asking for the cut; it is never automatic.

## Running a plan

The driver (`plan-session-driver.ps1`) comes from the `multisession-dev-plugin` plugin (therogueroadmap marketplace) and is the recommended setup for plans of three or more levels. Without it, autonomous mode falls back to one subagent per level, and interactive mode does not offer the driver option.

**Interactive:** before each plan, always ask, naming both options with their estimated cost:

- `driver` (`plan-session-driver.ps1`, one headless session per level).
- `subagent-driven-development`: one level per stretch, with approval stops and a cut between levels. Favored by pending PO decisions, certification with Playwright or open contracts.

Estimated cost, coordination only: expected subagents (two per pending task plus the final review) × USD per subagent, measured: driver 0.25; `subagent-driven-development`, session with level coordinators, 0.45. They were different plans and exclude implementers and reviewers.

**Autonomous** (no question asked): one or two pending levels: subagent per level; three or more: driver. Count the pending levels from the checkpoint (`scripts/driver-prepare.ps1 -CheckOnly`). Subagents `claude` + `opus`, in series and without a copy of the plan. Two runs on the same repository, always in series.

**With driver** (procedure: `driver.md`):

| | Interactive | Autonomous (`/goal`) |
|---|---|---|
| Prepare the copy | Orchestrator | Orchestrator |
| Launch | The user, with the orchestrator's command | The orchestrator, `run_in_background` |
| While it runs | The session ends | The session stays open and watches |
| Resume | `/clear` + startup prompt | The same session |
| Decisions | In the chat | `AskUserQuestion` |

The dashboard opens in the browser, for monitoring.

## Autonomous mode

1. **Launch.** The user's only message: the prompt's `/goal` line. During the run they only answer inside dialogs:
   ```text
   /goal every step in the map of <path>/STATE-<topic>.md is done or discarded by the user, or the last message ends with `Blocked: user —` after asking with AskUserQuestion; follow <path>/ORCHESTRATOR-<topic>.md with the rogue-workflow:orchestrator-session skill
   ```
   Deferred or rejected gate: `discarded by the user` in `Steps`. After stopping on `Blocked: user`, the user acts and pastes the line again.
2. **First action.** No "table only" reply: read what the prompt lists, show the step table and start.
3. **Decisions up front** (untested). Before the first `auto`, ask for whatever the map will need (branches, Jira keys, paths, budget and, with a driver, its cost cap) in a single `AskUserQuestion`; if nothing is missing, do not ask. The cost cap is optional: ask once, with "no cap" as an option, unless the user already decided it. Without a figure, record "no cap" and launch without `-MaxCostUsd`; never record it as pending, ask again or hold the launch for it.
4. **Subagent per step.** Each non-trivial `auto` (writing, review, certification…) goes to a `claude` + `opus` subagent (mechanical: `rogue-workflow` table). To run a plan (only with one or two pending levels), one per level, which invokes `rogue-workflow:subagent-driven-development`. Contract:
   - Report of ≤ 15 lines: result, verification with exit code, commits, gates. If something is missing: SendMessage to the same subagent.
   - Facing a gate it does not act: it describes it with options and a recommendation.
   - It carries the project's prohibitions and the one on push, PR, merge, deploy and Jira writes.

   No `/clear` and no cut per level. After each report: verify, update the state and show the step table.
5. **Gates.** Always with `AskUserQuestion`, never in text (the `/goal` evaluator loops). The coordinator raises the returned gates; only it executes a `gate:external`, after the answer in the dialog.
   **User blocks.** Only on an observed access error (expired credential, session command, denied call, action outside the environment); the session resolves content errors itself. Ask once:
   - Action outside the session (console, dashboard, third party): `AskUserQuestion` with "Done, retry / Discard the step / Pause"; the open dialog is the wait.
   - Action inside the session (`/mcp`, `/login`): write `Blocked: user — <what is missing>` in "Open blocks", repeat that line at the end of the last message and end the turn. No more messages, agents or probes until the user writes; on resuming, remove the marker.
   - After the action, a single probe (one tool, report ≤ 3 lines); on the first failure of the same kind, ask again.
6. **Park and continue** (untested). If there are `auto` steps independent of the gate, note it in "Open blocks", continue and group the questions in one `AskUserQuestion`; a `gate:external` or `gate:deliverable` with immediate dependents goes at once.
7. **`wait:external`** (untested). ScheduleWakeup or Monitor; does not hand back control.
8. **Context as a safety net.** If it reaches the `rogue-workflow:context-phase-cuts` threshold, wait until no drivers are left, update the state, raise the cut with `AskUserQuestion` (`/clear` and paste the `/goal` line again) and wait.
9. **Back to interactive.** After `/goal clear`, write `Current mode: interactive`; no `/clear` or close until this session's drivers finish.

## Common mistakes

| Mistake | Fix |
|---|---|
| Reading the whole plan or a diff "to understand" | Explore with a report cap |
| Driver: copying without `driver-prepare.ps1`, editing the copy, watching with logs or diffs, judging liveness by `globalStatus`, answering in the dashboard | Follow `driver.md`: always prepare, fix the source, `driver-watch.ps1`, heartbeat and PID, `driver-send.ps1` |
| Adding your own re-review cap | The `rogue-workflow` fix loop sets it |
| `/clear` without pasting the `/goal` line again | Autonomous state with no `/goal` objective: say so, offer the line and continue as interactive until it is pasted |
| Subagent without a report | One retry with a new prompt; if it fails, gate with `AskUserQuestion` |
| Dirty tree, doubtful base branch, red suite at closing | `gate:product` in a dialog |
