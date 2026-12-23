# Driver

> Requires `multisession-dev-plugin` (therogueroadmap marketplace): it is the recommended setup for plans with three or more levels. Without it, the orchestrator runs one subagent per level (`rogue-workflow:subagent-driven-development`). The scripts are PowerShell 7 (Windows).

Scripts: `pwsh -NoProfile -File "<skill dir>/scripts/<script>" <parameters>`, where `<skill dir>` is the base directory of `rogue-workflow:orchestrator-session`. "Status": `<repo>\docs\superpowers\plans\.driver-status.json`. "Ask": `AskUserQuestion` in autonomous mode; in interactive mode, chat.

## 1. Prepare

On the hotfix branch with a clean tree:

`driver-prepare.ps1 -SourcePlan "<source plan>" -Repo "<repo>" -Branch "<branch>" [-MaxCostUsd <n>] [-CheckOnly]`

Prints `levels:`, `copied:` and `command:`. `ERROR <code>` (exit 1): nothing is copied. Fix the source, never the copy. Prepare after changing the source and before every launch. `-MaxCostUsd` is optional: without a figure from the user, omit it (no cap) and launch; it is not missing data.

| Code | Remedy |
|---|---|
| `BRANCH` | Ask (wrong repo or branch) |
| `TREE` | Uncommitted changes: ask. Target not ignored: ask whether to ignore `docs/` in `.git/info/exclude` |
| `MAP` | In `## Dependency Map`: `Level` (or `Nivel`) column last, starting at 0 with no gaps |
| `PROHIBITIONS` | The plan must prohibit push and deploy |
| `REFERENCE` | Fix in the source the broken path or the one that leaves `docs\superpowers\`, or `-SourcePlan` |
| `COLLISION` | Two sources for one target, source inside the copy, or a foreign file: ask |
| `PRIOR_REVIEW` | With `DONE` for this plan, close (5); otherwise ask and move that file to the source under another name |
| `DRIVER_ALIVE` | Do not launch: watch that driver |

`WARNING CHECKPOINT`: repair the source checkpoint before launching. `WARNING REFERENCE`: an absolute path is missing.

## 2. Launch

One driver per repository; different repositories, in parallel. Before launching, a dependency between them is checked in the other one's checkpoint (if it closed, the `.done.json` of its source). A cost cap answered in advance goes to `DECISIONS-<topic>.md`.

**Autonomous:**
1. With Bash, record the previous identity (empty without status):
   `pwsh -NoProfile -Command '$s=gc -Raw -LiteralPath "<status>" -EA Ignore|ConvertFrom-Json; "$($s.driver.pid)$($s.startedAt)"'`
2. Run the printed `command:` with the PowerShell tool and `run_in_background`. Do not read its output.
3. Startup `Monitor`, `timeout_ms` 180000:
   `pwsh -NoProfile -Command 'do{Start-Sleep 2; $s=gc -Raw -LiteralPath "<status>" -EA Ignore|ConvertFrom-Json}until(($p=$s.driver.pid) -and "$p$($s.startedAt)" -ne "<previous>"); "pid $p"'`
4. With `pid <n>`: record repo, PID and folder in "Running drivers" and watch.
5. If the `command:` ends or the timeout expires without that line: report and ask. Do not relaunch while it is still running.

**Interactive:** record repo, folder and previous identity (step 1; PID pending), hand over the command and end the session. When resuming, record the PID from step 3.

## 3. Watch

`Monitor` with `pwsh -NoProfile -File "<skill dir>/scripts/driver-watch.ps1" -Repos "<r1>;<r2>"` and `timeout_ms` 1800000; re-arm when it expires.

- Line: `<repo> | <state> | level n/t | <reason>`. It repeats on re-arm: an `AWAITING` already handled is new only if its `awaiting.since` changed.
- No polling of your own (except at startup) and no reading of logs, diffs or transcripts. Liveness is judged by heartbeat and PID.
- Between events, the session does nothing.
- When switching to interactive with a driver in the background: watch and relay decisions until it ends.

## 4. Stops and errors

Orders: `driver-send.ps1 -Repo "<repo>" -Action …`. `BLOCKED`, `FAILED` and `tope_costo` (cost cap): origins of `AWAITING` (they start the reason).

| Situation | Action |
|---|---|
| `BLOCKED` | Ask; answer to a file in the scratchpad; `-Action answer -TextFile "<file>"` (max. 4,000 characters, no `PLAN_STATUS`) |
| `FAILED` | Ask: `-Action retry -Mode session\|level` or `-Action stop` |
| `tope_costo` | Ask; `-Action set-params -MaxCostUsd <n>` and then `retry -Mode level`; or `stop` |
| Quota | `stop` if it is waiting; wait for the reset (with no known time, ask) and relaunch |
| `DRIVER_DOWN` | Report and relaunch from the checkpoint. If prepare returns `DRIVER_ALIVE` (PID alive, heartbeat late), do not launch: ask |
| `NO_STATUS` and watching ends | Check the path and whether there was a launch |
| Timeout expired (480 min; final state `BLOCKED` or `FAILED`, `STOPPED` with cap) or another `STOPPED…` | Ask before relaunching |
| Final state `BLOCKED` or `FAILED` without waiting (no channel) | Decision to the source, prepare and relaunch |

Relaunch: sections 1 and 2.

| `driver-send.ps1` output | Action |
|---|---|
| `applied:` (0) | Keep watching |
| `rejected:` (1) | Show the detail (cap: `set-params`; not resumable: `-Mode level`; no budget: `stop` and relaunch); unusable channel: ask for the answer in the dashboard (exception) |
| `ERROR STATE` (1) | Action not allowed (see `allowed`; only `stop` may remain) or publication not confirmed: check `control.last` before resending |
| `ERROR PENDING_ORDER` (1) | Do not delete or resend without checking `control.last` |
| `ERROR NO_DRIVER` (1) | `driver-watch.ps1 -Repos "<repo>" -Once` and apply the previous table |
| `ERROR TEXT` or `PARAMETER` (1) | Fix and resend |
| No confirmation (2) | Pending or already applied: do not resend; after 30 s, look for its id in `control.last`; if missing, unusable channel |

Every decision goes to `DECISIONS-<topic>.md`; if it changes the plan, the source is fixed. If it affects pending levels of a live driver (they read the old copy): `-Action stop`, with no prior `answer`, so it applies to them; once the driver ends, fix, prepare and relaunch.

## 5. Close

With `DONE`: `driver-close.ps1 -SourcePlan "<source plan>" -Repo "<repo>"`. Read only its output; record verdict and SHA (`git -C "<repo>" log -1 --format=%h`) in the state file and remove the row from "Running drivers". If it fails (`ERROR NO_DONE` or another), fix the cause and repeat; do not delete by hand.

## 6. Limits

- Sessions without MCP: a level that needs it is a gate.
- The `plan` profile does not cover deploys without `git push` or certification databases.
- Close with final review: the plan must declare the base branch.
- The dashboard shares the orders `.tmp`: do not answer in both at the same time.
