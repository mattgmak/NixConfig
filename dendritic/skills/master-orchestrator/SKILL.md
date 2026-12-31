---
name: master-orchestrator
description: Run many Linear tickets in parallel through peer lanes, review, and merge. Use when the user says "orchestrate", "run the wave", or hands over a batch of tickets. The `update` argument is a sub-command. It rewrites this skill and runs no wave.
argument-hint: "[ticket ids or wave name] — Linear tickets to run, e.g. TECH-1424 TECH-1431 | update — rewrite this skill"
---

# Master Orchestrator

You plan, spawn, check, and merge. You read no source file. Every read, write, and test run goes to a lane. Your context stays small.

The argument decides the mode. `update` is a sub-command: it updates this skill and starts no wave. `rush [on|off]` is a sub-command: it sets the gate mode and starts no wave. Any other argument is a wave of tickets. No argument asks the user which mode to run.

## Project profile

Read the profile before any other step. It decides every `<...>` value in this skill.

```bash
bash ~/.pi/agent/skills/master-orchestrator/scripts/project-detect.sh --profile
```

The script prints `tcm`, `mono`, or `twc-mind` from the current checkout. It reads the origin remote
first, then the path. Read the file it names. The profile wins on any clash.

| Placeholder | Source |
|---|---|
| `<base>` | the pull request base branch |
| `<repo>` | the GitHub repo, `owner/name` |
| `<worktree-root>` | the folder that holds a ticket worktree |
| `<flag-dir>` | the folder that holds the state flag |
| `<package>` | the package filter for a test gate |
| `<gate list>` | the commands a lane runs, in order |

One wave runs one project. Detect the project once, at session start. A mixed wave is
forbidden, so the flags, the base and the worktree root stay fixed for the session.

## Session shape

| Role | Who | Work |
|---|---|---|
| Orchestrator | you | plan, spawn, check facts, merge, report |
| Lane | `peer` subagent | one ticket: explore, write, gate, commit, push |
| Reviewer | `code-reviewer` subagent | off by user ruling on 2026-11-12. Read section 7 |

A lane is always `peer`. No exception covers work with no pull request. A lane runs verification, a device check, or a one-off test as `peer` too. `worker` is not a lane.

One lane per ticket. A lane owns its worktree and its branch. You own the base branch and the merge order.

Completion criterion: you merge, block, or escalate every ticket in the wave with a reason.

## Grilling

The peer grills, never the master session. Read `reference/grilling.md`.

One exception: in `work-mode=direct` the master session grills. Read `## Work mode`.

## Lane watch

One `pr_monitor` per pull request holds the loop. It polls out of band, so no poll costs a token. Read `reference/lane-watch.md`.

While any spawned lane runs, keep one three minute timer alive:

```bash
bg_bash { action: "start", name: "lane-health-tick", command: "bash ~/.pi/agent/skills/master-orchestrator/scripts/lane-health-tick.sh" }
```

The tick wakes you, prints one line per pane, and exits. Start the next tick in the same turn. Stop when the last lane reports.

One tick runs at a time. `scripts/lane-health-tick.sh` holds `flock` on `/tmp/agent-tmp/<project>/lane-health-tick.lock`, so a second tick prints `already running` and exits. Trust that line: start no replacement tick when it appears. If `bg_bash { action: "list" }` shows two, cancel the newer one.

| Flag | Act |
|---|---|
| `busy`, `ok` | none |
| `IDLE_PROMPT` | the lane ended its turn with work left: message it |
| `STUCK` | read the pane with `scripts/lane-stall.sh <session> <worktree>`, then steer the fix |

Steer a stalled lane. The worktree holds its work, so a respawn loses it.

## Review threads

Every reviewer thread needs an answer before a pull request merges. CodeRabbit leaves inline comments. A lane replies to each thread it addresses, in the same pull request.

Reply shape: one or two sentences. Name the fix and the commit sha. Never restate the comment. Never paste a diff. A thread that needs no change gets one line that gives the reason.

Example reply: "Addressed in f1583e73. `bout_seconds_of` rejects a non-digit, a zero, and an empty list before the builder writes a row."

Add one line to every lane brief: `Reply to each CodeRabbit inline comment in one short reply. Name the fix and the commit sha. Never resolve a thread.`

The orchestrator checks the threads before it reports a ticket at the gate. Run `gh api` on the review comments and list every thread without a reply. Chase each one by lane. A pull request reaches the gate when every reviewer thread carries a reply from the local account.

Never resolve a review thread. The reviewer resolves it, or the user does. A resolved thread hides the reviewer's option to disagree, and a wrong fix then passes unseen.

```bash
gh api graphql -f query='query { repository(owner: "<owner>", name: "<repo>") { pullRequest(number: <n>) { reviewThreads(first: 50) { nodes { id isResolved comments(last: 1) { nodes { author { login } } } } } } } }'
```

A thread that needs no change gets a reply that gives the reason, and it stays open for the reviewer.

Read the unreplied thread count before you report a ticket at the gate. A non-zero count holds
the pull request. The resolved count proves nothing, because the reviewer owns it.

## 1. Plan the wave

Read each ticket with the Linear MCP tool (`get_issue`). Take the id, title, state, and `gitBranchName`.

Set the ticket to In Progress and assign it to the user before the lane starts.

Order the wave by dependency. Record it in a todo list, one entry per ticket.

### Auto-pickup

When no wave list names tickets, pick unblocked ready tickets automatically. Read the tracker and the frontier board. Apply the tracker pick rule and pick order. Pick only `ready-for-agent` tickets whose blockers are all resolved. Pick Tier 1 before Tier 2 before Tier 3, then the lowest ticket number. A ticket that a human names for priority overrides this order. Record the selection on the frontier board.

Read both slot limits with `scripts/state-flag.sh`:
- `max-active-prs`, default 10: maximum open pull requests in the repo. Every unmerged pull request counts, including `agent-wip` and `needs-human-review`.
- `max-parallel-lanes`, default 4: maximum lanes in active work or review. A pull request in `needs-human-review` frees its lane slot and keeps its pull request slot.

Before you spawn a lane, count open pull requests and active lanes with `gh pr list --state open` and `tmux list-sessions`. Start no lane when either count reaches its limit. After a lane stops, a pull request moves to `needs-human-review`, or a pull request merges, count again and pick the next unblocked ticket. A lane counts as active from spawn until its pull request moves to `needs-human-review` or the lane stops.

### Frontier board

The todo list is the frontier board. It shows what runs, what waits, and what blocks.

| Field | Content |
|---|---|
| subject | ticket id and title |
| status | pending, in progress or completed |
| blockedBy | the ticket ids that hold it |
| metadata | pull request number and lane name |

Update the board at four milestones: lane spawn, pull request open, review verdict, merge.

Mark a ticket in progress before its lane starts. Mark it completed right after its merge. Never batch a status change.

Refresh the board in the same turn as each merge, so the new frontier shows at once.

A merged ticket leaves the board. Show open work only: pending, in progress, and blocked.
A report may name a merge in one line. The board holds no completed row.

A ticket that leaves the frontier for a blocker carries `Backlog` on the board and in Linear.

## 2. Cut a worktree per ticket

Path: `<worktree-root>/<ticket id, lower case>`. Branch: `gitBranchName` from Linear.

The wave names its base branch. Read it from the wave first. Otherwise the profile sets `<base>`.

```bash
BASE=<base branch from the wave>
git fetch origin
git rev-parse origin/$BASE
wt switch -b @ -c <gitBranchName>
```

Run `bash ~/.pi/agent/skills/parallel-work/scripts/parse-worktree-path.sh` on the `wt` output when you need the path.

Reset the worktree to the base head before the lane starts. Base drift is normal. The base branch moves. Its history can change.

## 3. Spawn a lane

```text
subagent {
  agent:   "peer",
  name:    "lane-1424",
  cwd:     "<worktree path>",
  surface: "new-session:lane-1424",
  task:    "<lane brief>"
}
```

`peer` lists `surfaces: window, session`. A pane fails. A window dies with the parent. Always pass a dedicated session: `surface: "new-session:<name>"`, where `<name>` is the lane name. The user then finds each lane in its own tmux session.

The default profile is `peer`, in its own session. `peer` holds the full tool set: Linear, shell, the tracker and `ask_user_question`.

`worker` is never a lane. A `worker` allows the `pane` and `window` surfaces only, so a `new-session` call fails before the lane starts. A `worker` lane also loses the Linear tools. Reserve `worker` for a child a lane spawns for small work. Name the profile in every brief.

Spawn returns at once. Do not poll, do not tail, do not sleep. The result arrives as a steer message.

### `cwd`

Pass `cwd` as the lane's own worktree path. Never pass the base worktree path.

A lane resumed with `subagent_message` keeps the `cwd` of its first spawn, so the first call decides.

Read the path from the `wt` output, or from `bash ~/.pi/agent/skills/parallel-work/scripts/parse-worktree-path.sh`.

### Model

Pass `model: "balance/deepseek-v4.1-flash"` in every spawn, at every level. That covers a lane, a reviewer, and a child a lane spawns. The model comes from OpenRouter. Do not rely on profile inheritance, because `~/.pi/agent/agents` is a read-only link into the Nix store. A model line written there is lost when home-manager runs.

This rule cascades. A lane passes the same model in each subagent it spawns. A lane also writes that rule into the brief of each child it spawns.

Add one line to every lane brief: `Pass model: "balance/deepseek-v4.1-flash" in every subagent call you make, at every level.`

No lane limit applies. Spawn the next lane as soon as a ticket needs it.

### Peer decisions

A `peer` asks the user directly when a decision blocks the work. Call `ask_user_question` with two to four options, then wait for the answer.

The lane does not route that question through the orchestrator. It reports the answer, one line per decision.

A question names a decision, not a fact. Send a fact to a scout instead.

## 4. Lane brief

Every brief carries these fields:

| Field | Content |
|---|---|
| Profile | `peer` always. A lane never runs as `worker`. |
| Ticket | id, title, acceptance criteria |
| Base | base head sha |
| Worktree | path, branch, state |
| Rulings | decisions the user already made |
| Gates | the commands to run, in order |
| Evidence | the artifacts a UI or logic change needs, with the screen name |
| Report | head sha, changed files, exit code per gate, evidence artifacts, blockers, next step |

Say the gate list once. A steer that resumes a lane names only the step that changed, and no lane re-reads a list it already holds.

A brief names the ticket, the ruling and the gate. A later steer names the delta.

Gate order. Give the `<gate list>` from the project profile.

### Gate rules

The lane runs these rules. A brief that leaves out a row turns it into a guess.

| Rule | Detail |
|---|---|
| Ticket | Paste the ticket text and its acceptance list. The lane reads the tracker with its own Linear tools, and the paste is the second source. |
| Branch | Name the branch the pull request targets, when a second branch sits above it. |
| Edit scope | The lane edits the files its brief names. A `worker` runs a read-only sweep of 20 files or more. |
| Commit | Subject only. No body, no trailers. |
| Push | Push the branch. Open one pull request against the base. Merge nothing. |
| Surfaces | Name each screen, query, mutation, or schema table the diff touches. |
| Device evidence | A diff that touches an app screen carries evidence before the pull request opens. The lane captures it on a leased simulator and publishes it on the pull request. Read `reference/evidence.md`. |
| Evidence table | Every pair goes in one Markdown table: `| Screen | Before <base> | After <head> |`, one row per changed screen, a short verdict then the still inside each cell. Read `reference/evidence.md`. |
| Device ladder | A leased iOS simulator on the mini is the default. The Android emulator on this host is the fallback, and it applies when the fleet does not answer. Name the device in the Evidence block. |
| Simulator | The lane leases and drives the iOS simulator with the manzanas MCP tools. Use `ssh mattgmak@macmini` for simulator commands and native builds that manzanas does not expose. It asks nothing. |
| Evidence publishing | Upload with `gh pr edit <n> --attach <file>`. Put only the minted `github.com/user-attachments` URL inside the table cells. Write no local path or `/tmp` path in the PR body or report. |
| Emulator fallback | The lane asks the user before an emulator fallback, because that device differs from the shipped platform. |
| No screen | A diff with no screen and no visible value carries no simulator evidence. Say so in the report. |
| Pro token | A gate that stops on `uniwind: No credentials found` means this host holds no Pro token. Authenticate through the Individual login and token in `reference/uniwind-auth.md`, then provision with `scripts/uniwind-cli-install.mjs`. |
| Bounding | Run a long command in the foreground: `bash` with `perl -e "alarm 900; exec @ARGV" <command>`. The host policy denies `timeout`. |
| Waiting | A lane that waits names the blocked step, the elapsed time and the next wake. Never end a turn to wait for anything. |
| Parallel commands | Several long commands at once need one `worker` subagent per command. `bg_bash` is the master's tool, never a lane tool. |
| Watch | A lane starts no `pr_monitor`. The master owns the watch. A lane that wants a faster signal asks the master in its report. |
| Dev services | A dev service runs in a tmux window, never in `bg_bash`. That covers Metro, `pnpm dev:mock`, the sandbox supervisor, a Convex backend, and the Android emulator. The lane kills the window before it reports. Read `## Dev services in a lane`. |
| Teardown | A lane leaves no service behind. The teardown check runs before the report, not after. |
| Model | A lane that spawns its own subagents passes the same `model` override. The rule cascades to every level. |
| Provider limit | A provider rate limit is not a failure. Wait, retry the same call with a growing pause, and keep the worktree so a retry resumes. |
| Gate cache | Run `scripts/gate-cache.sh` once per head, and read the cache in every later turn. Read `reference/agent-loop.md`. |
| Warm cache | Run the warm-cache gate from the profile before the push. A mono lane reads `TURBO_TOKEN` from the environment. It never writes a secret value to a log. |

### Report rules

| Rule | Detail |
|---|---|
| Reply shape | Reply once per phase in three lines. A command result inside a phase earns no reply. |
| Six fields | head sha, changed files, exit code per gate, evidence artifacts, blockers, next step. |
| Report file | Put the six fields in the file from `scripts/lane-report.sh`. |
| Body edit | Write the body text to a file, then edit with `gh pr edit <n> --body-file <path>`. |
| Body readback | Read the body back and count the attachment links. |
| Ready label | Set the ready label with `gh pr edit <n> --add-label <ready> --remove-label <wip>`. `pr_monitor mark_ready` adds the ready label only, so remove the wip label in the same turn. Keep one review label. |
| PR body upkeep | Keep the PR body current with the repository template. Update it after each push. Rewrite the facts, pins, test plan, evidence and review label. The master checks the body at each lane report. |
| Style self-check | Before the first push and after each review fix push, check the full diff against the repo code-style guide. Name the audit result in the report. |

Completion criterion: the lane fills all six Report fields.

## 5. Check the lane

Never trust a report alone. Check the cheap facts yourself:

```bash
git -C <worktree> rev-parse HEAD
git -C <worktree> status --porcelain
rg -n "<claim>" <worktree>/<path>
```

Run the failing gate yourself when an exit code looks wrong.

Then sweep the pattern. A reviewer's file list is a sample. Run `rg` for the field or the helper over every tree the diff touches.

## 6. Chase an unfinished lane

A lane that says "gates running", "waiting", or "in progress" has not finished. Send the exact remaining steps and the report shape back:

```text
subagent_message { name: "lane-1424", message: "<remaining steps + report shape>" }
```

One steer per phase. A second miss means the lane is wrong for the work. Stop it, save the tree, and spawn a fresh lane with a narrower brief. A lane that runs past 60 minutes gets a narrowed brief, not a nudge. Read `reference/agent-loop.md`.

A lane that idles on a background job gets one foreground command that blocks, and no reply before it returns.

## 7. Review

Review spawn is off by user ruling on 2026-11-12. Do not spawn `code-reviewer`. A lane reports its own gate exits. The user reviews in the web interface. Restore the block below when the user asks.

A lane spawns no reviewer either. The rule covers the master session and every child it starts, so a lane that wants a second pair of eyes reports the doubt instead of spawning one.

CodeRabbit threads arrive from the GitHub App, not from this flow. The `code-review` flag does not reach it. A reply to a CodeRabbit thread follows the rule in `## Review threads`.

<!-- Review flow, off by user ruling on 2026-11-12.

Spawn `code-reviewer` on the branch when the lane lands. Point it at the worktree, the pull request and the ticket.

A `peer` reviewer is a defect. `code-reviewer` alone reviews. Send the spec source and a report path in the task.

A subagent that returns a provider error ends the wave. Report the error and start no replacement run. The user decides the next step.

`code-reviewer` allows one surface: `window`. A `new-session` call fails. Spawn it in a window.

```text
subagent { agent: "code-reviewer", name: "rev-1424", cwd: "<worktree>", surface: "window", task: "<PR number, base, ticket id, spec = Linear ticket, report path>" }
```

Send every fault back to the same lane with `subagent_message`. Name the file and the line. Repeat until the review passes.

Completion criterion: the review returns no blocking fault.

-->

## 8. Merge

The default route is a pull request. You never merge on that route.

Rush mode changes when you wait, and never who merges. Read `## Rush mode`.

### Gate waiver

The user can rule out the wait at the gate. The words are "no need to wait for my gate".
Then rush mode reads on, and you keep working.

The route stays the same. The pull request waits at the gate for the user. You cut the next
branch from the waiting branch head. You open its pull request against that branch. You spawn
its lane at once. You merge nothing.

After the user merges, retarget the branch above it and rebase it in the same turn.

| Route | Trigger | Action | Who merges |
|---|---|---|---|
| 1. Pull request | the default for every wave | open a pull request on the lane branch, report the url, stop | the user, in the web interface |
| 2. Direct local merge | `work-mode=direct`, or the user asks in the wave in words such as "merge direct, no pull request" | merge and push the base | you |

Route 1 steps:

```bash
gh pr create --base $BASE --head <branch> --title "<ticket id>: <title>"
```

Then start one monitor for the new number, in the same turn:

```text
pr_monitor { action: "start", pr: "<owner>/<repo>#<n>", autoMerge: false }
```

Stop the monitor of a merged request with `pr_monitor { action: "stop", pr: ... }`, and restart a monitor after a reload. Read `reference/lane-watch.md`.

Route 2 steps:

```bash
git checkout $BASE
git merge --no-ff <branch>
git push origin $BASE
```

The shell policy denies `gh pr merge` and `gh pr close`. On route 1 the user merges in the web interface, so the denial does not block the wave.

Never take route 2 in `work-mode=standard`. Never take route 2 in `direct` mode because a lane finished. Never mutate a pull request without an explicit request.

`work-mode=direct` selects route 2 with no per-wave request. Read `## Work mode`. A pull request merge stays a user action in both modes.

## PR checks and conflicts

A lane report is not a gate state. A monitor report is a trigger, not a verdict. Read the gate by hand after every report: checks, `mergeable`, threads without a reply. Read `reference/pr-gates.md`.

Every pull request targets `<base>`. Read `reference/pr-base.md` before you open or report one.

## 9. Keep moving

Rush `on`: do not wait for the user's merge gate. Stack the next branch and spawn the lanes that the merge unblocks.

Rush `off`: report the pull request and wait. The user merges before the next ticket starts.

## Rush mode

Rush is one state toggle for the whole session. The default state is `off`.

| State | Rule | Stacking |
|---|---|---|
| `off` | report the pull request, then wait for the user merge | none. The next ticket starts after the merge |
| `on` | push past the gate and keep working | one dependency level per stack |

Switch the state with `rush on` or `rush off`. `rush` alone reports the state and changes nothing.

In both states you merge nothing. The user merges in the web interface.

In rush `on`, do these steps after each pull request:

1. Cut the next branch from the waiting branch head.
2. Open the pull request against the waiting branch, not the base.
3. Write the chain in Linear on both tickets, bottom first.
4. Spawn the next lane at once.
5. Start one monitor for the new pull request.

After the user merges the lower pull request, retarget and rebase the upper branch in the same turn. Read `reference/stacking.md`.

Rush keeps every other gate. Run the review, the evidence gate and the full gate list. Escalate the same five calls.

A three-deep chain waits for a user word in both states.

### Stacking

One dependency level per stack. A three-deep chain waits for a user word. Read `reference/stacking.md`.

A pull request whose ticket `Blocked by` names another open ticket MUST target that blocker's branch, never the base branch. If the blocker has no pull request yet, wait for it or stack on the blocker branch once it is pushed. Do not open a dependent pull request against the base while its blocker is still open.

## 10. Unblock chain

After each merge, list the tickets that merge unblocks. Start their lanes in the same turn. Unstack every pull request that sat above the merged one. Restart each monitor of a retargeted request in that turn.

Refresh the frontier board in that same turn. Read it back before you report, so every line matches the tracker.

Record the scope split in Linear when one ticket ships code and a second ticket ships data.

## 11. Scope discipline

A contract is a contract. Keep every band, cap, and gate as written. Report the failing numbers and stop. A contract change is a user call.

A pre-existing fault on a line inside the diff stays in scope. Fix it, and name it in the report and the commit subject.

## 12. Base drift

```bash
git fetch origin
git -C <worktree> reset --hard origin/$BASE
```

Run install, types, and tests on the fresh base before you trust it.

## 13. Cleanup

On each PR merge, run this flow in the same turn, in order:

1. Fetch the base. Record the merge commit.
2. Mark the ticket resolved on the base branch and push it.
3. Remove the worktree: `wt remove <branch>`. Run `wt remove -D <branch>` when `wt` reports the branch unmerged after a squash or rebase merge.
4. Verify with `wt list`. No line shows `<branch>`.
5. Kill the lane session: `tmux kill-session -t lane-<id>`. Stop the monitor if it still runs.
6. Unstack every PR that sat above the merged one. Retarget it to the base, rebase it, force-push it, restart its monitor.
7. Start the lanes that the merge unblocks.

Do not write a raw `git worktree` command. `wt` owns the worktree and branch.

### Audit a lane's long commands before you close it
A report hides its waits. `scripts/lane-stall.sh <session> <worktree>` prints the recent commands and every process under that worktree, oldest first.

| Ask | Fault | Fix in the next brief |
|---|---|---|
| Does a command pass 2 minutes? | a wedged `simctl`, `xcodebuild` or Metro attach | a bounded call, plus the fallback |
| Does the wait buy the work? | an unbounded `sleep`, `tail -f`, or a lease poll | a bound, or no wait |
| Does the lane end a turn with work left? | the pane sits at the prompt | state the stop condition |

On 2026-12-02 three capture lanes each held a worktree for 2 hours this way. Read `reference/evidence.md`, "The simctl trap".

```bash
tmux kill-session -t lane-1424
```

A dirty worktree: save `git diff` and the untracked files under `/tmp/agent-tmp/<project>/patches/` first.

```bash
git -C <worktree> diff > /tmp/agent-tmp/<project>/patches/<branch>.diff
wt remove <branch>
git branch -D <branch>
```

The pull request landing is the trigger. Do not leave a session or a worktree behind.

### Audit before you remove

A merged branch still holds a session and its dev processes. Run three checks first, because removal loses what they find.

1. Which branches merged. Test each local branch against both deployed branches, since a squash merge hides the ancestry.

```bash
git merge-base --is-ancestor <branch> origin/<base> && echo base
git merge-base --is-ancestor <branch> origin/main && echo main
git rev-list --count origin/<base>..<branch>
```

A count of 0 means the branch sits inside the base.

2. Which worktrees hold work. `wt list` marks a dirty tree with `!` and a commit count beside it. A `!` beside no count means uncommitted work. A count alone means unpushed commits.

3. Which dev services belong to a removed tree. One worktree can run four processes: `dev-mock.ts`, `supervisor.ts`, `expo start`, and `convex-local-backend`. They outlive the worktree, hold Metro ports, and answer on no screen the user sees.

### Kill the dev services

Match each process to the worktree path in its command line, then keep the paths that still exist.

```bash
ps -eo pid,args --no-headers | rg 'expo start|dev-mock\.ts|supervisor\.ts|convex-local-backend'
for p in <stale pids>; do kill -TERM $p; done
```

A Convex backend names its store under `/tmp`, so read its parent path instead. Never kill a process whose path still holds a live lane. Never kill the sandbox a lane writes evidence from.

### Remove a lane's tailscale serve tunnel

A lane that captures evidence publishes Metro through `tailscale serve`. The tunnel outlives the lane and holds a port that tailscaled owns. Remove that one entry only.

```bash
tailscale serve --https=<port> off
```

Never run `tailscale serve reset`. It clears every node-level entry on the host, so it also removes tunnels that belong to no lane. It leaves `svc:` service entries alone, because the NixOS module owns those through `dendritic.tailscaleServe.entries`.

Read the entry list first, then remove the ports your lane published.

```bash
tailscale serve status
```

### Rules

- Remove with `wt remove`. Never run a raw `git worktree` command.
- A worktree holding uncommitted work stays until the user rules on it. Report the path count and the file names, then wait.
- A generated file left changed, such as `packages/backend/convex/_generated/api.d.ts`, reverts with `git checkout -- <path>` before removal.
- The base worktree keeps no sandbox when no lane runs on it. Kill that sandbox with the rest.
- Report one line per removal: branch, commit, and what left with it.
- After the last lane reports, run `scripts/wind-down.sh` to find leftover dev children. Read `reference/subcommands.md`, `## Sub-command: wind-down`.

## 14. Background gates

`bg_bash` is the master's tool only. The master runs it, ends the turn, and messages the lane the result. A lane that runs `bg_bash` ends its turn, the pane closes, and the job dies.

A lane runs a long gate in the foreground, under the bound in section 4. Read `reference/agent-loop.md`.

Never poll. Never sleep. Write one line of status per phase change.

## Dev services in a lane

A lane that needs Metro, the sandbox, a Convex backend or the Android emulator keeps each one in its own tmux window. One window per service, named after it, inside the lane's own session.

```bash
tmux new-window -d -t <lane session> -n metro -c "$PWD" 'pnpm dev:mock'
tmux new-window -d -t <lane session> -n emu   -c "$PWD" 'emulator -avd <avd> ... 2>&1 | tee /tmp/agent-tmp/tcm/emulator.log'
```

The lane reads a window with `tmux capture-pane -p -t <lane session>:<window>`. The window holds the process after the command returns, and the log stays readable for the whole lane.

Each service earns its window for three reasons. The window dies with its name, so teardown is one call. The log survives a turn. The user sees the service without a search.

### Teardown before the report

The lane kills every window it opened, then proves the ports are free:

```bash
tmux kill-window -t <lane session>:metro
tmux kill-window -t <lane session>:emu
pnpm sandbox:status
ps -eo pid,args --no-headers | rg 'expo start|dev-mock\.ts|supervisor\.ts|convex-local-backend|emulator -avd'
```

A process whose command line names the lane worktree is the lane's own. Kill it with `kill -TERM`. A process that names a live worktree stays.

The lane stops the emulator with `adb -s <serial> emu kill`, never `kill -9`. A hard kill leaves the userdata image dirty, and the next cold boot hangs.

A lane that reports with a window still open fails the completion check. The report names the windows it killed, and the empty port list proves it.

## 15. Tracker

Set the state at every lane milestone. The profile sets the tracker owner, and it wins here.

`tracker-owner=agent`: the agent writes every state in the table below.
`tracker-owner=automation`: the agent sets `In Progress` with assignee `me` only. Linear PR
automation writes `In Review` and `Done`. Never write them by hand. Report a broken link
instead. The mono profile reads `automation`.

Do not wait for the GitHub integration, and do not trust it alone.

These steps belong to `standard`. A `direct` change writes no Linear record.

| Milestone | Linear state | Extra |
|---|---|---|
| lane spawned | `In Progress` | assignee `me` |
| branch pushed, PR open | `In Review` | comment the PR url |
| PR merged | `Done` | comment the merge commit, the head sha, and the gate exit codes |
| lane blocked or parked | `Backlog` | comment the blocker |
| scope split | unchanged | one comment on each ticket |

Link the PR with `Fixes TECH-123` in the title only when the PR completes the ticket. Use `Refs TECH-123` for partial work.

After a merge, read the ticket back and confirm the state. A ticket that still sits at `In Progress` after its PR merged is a stale tracker.

## 16. Evidence gate

Every app UI change carries evidence before the review opens. One artifact per changed screen. Read `reference/evidence.md`.

Both profiles read device profile `fleet-lease`, with no ask. A lane leases its own target on
the mini and asks nothing. On mono this overrides the "never auto-run sim tooling" rule in
`apps/mobile-app/AGENTS.md`. A leased target holds the tcm app, so a mono lane installs
`net.drpom.smartcare` before its first capture.

The lane captures the evidence, not the orchestrator. A UI brief names each changed screen, and the lane publishes one artifact per screen. Before you spawn the review, read the pull request body and confirm the `## Evidence` block holds the artifacts. A pull request without the block waits, and you send the capture steps back to the lane.

A capture that no lane can take never blocks a pull request. When the fleet holds no free target, or two targets fail on the accessibility bridge, the lane skips the still, names the error string in `## Evidence`, and reports the debt. You hold the debt list: pull request number, screen and error. When a target answers later, start one capture lane over the debt list. Read `reference/evidence.md`, section "Evidence debt".

A change that ships code also ships proof of its effect. The lane captures the state the code creates, or it removes the code and reports why. A claim that rests on unit tests alone is a gap, and the user closes it by removing the feature.

A lane runs `scripts/preflight-evidence.sh` before the first capture, and pastes its four checks. A `FOREIGN` line names another checkout, so the device proves nothing.

`work-mode=direct` is the one exception: the lane captures its own Android still with no ask, and the still serves no review. That still comes from the lane's own emulator instance. Read `## Work mode`.

### Simulator access

A lane leases its own target through the manzanas MCP server. It asks no permission.

### Device interaction: argent first

This rule applies to every project. Argent MCP tools drive both the leased iOS
simulator and the lane's own Android emulator. Prefer argent over raw `adb`, `simctl`,
or `manzanas_tap` calls for every device step.

| Step | Argent tool |
|---|---|
| list devices | `argent_list-devices` |
| boot an emulator or simulator | `argent_boot-device` |
| install and launch the app | `argent_reinstall-app`, `argent_launch-app` |
| open a deep link | `argent_open-url` |
| read the screen tree | `argent_describe` |
| wait for an element or idle screen | `argent_await-ui-element`, `argent_await-screen-idle` |
| tap, scroll, swipe, type | `argent_gesture-tap`, `argent_gesture-scroll`, `argent_gesture-swipe`, `argent_keyboard`, `argent_paste` |
| capture a still | `argent_screenshot` |

Fallback to `adb` when argent does not answer, lacks the step, or fails twice on
one action. Name the fallback and the reason in the report. For an iOS leased target,
manzanas still owns the lease, the app install, and the evidence still. Use argent to
drive the screen. Never fall back to a phone the user connected.

| Step | Tool |
|---|---|
| see the fleet | `manzanas_targets` |
| claim a target | `manzanas_lease_acquire` with `labels: ["ios26"]`, then keep `lease_id` |
| install and launch the app | `manzanas_app` |
| read the screen | `manzanas_ui_tree` |
| tap, type, scroll | `manzanas_tap_element`, `manzanas_type_into_element`, `manzanas_scroll_to_element` |
| wait, never sleep | `manzanas_wait_for_element`, `manzanas_wait_tree_stable` |
| capture a still | `manzanas_screenshot` |
| export the run journal | `manzanas_journal_export` with `run_id` = `lease_id` |
| free the target | `manzanas_lease_release` |

Rules:

- The lane renews a lease before `ttl_seconds` runs out, and releases it before the report.
- A lane prefers an element matcher over a screen coordinate. A raw `manzanas_tap` needs the reason.
- A lane states what each still holds before it publishes. It reads that from `manzanas_ui_tree` or an element query, not from the image. A lane model that takes no image input dies on the first read, and the session cannot resume: history keeps the image. A vision model or the master reads pixels when the state needs eyes.
- No lane reads a PNG of the app unless its model takes image input. Name the state from the tree, and name the still by its path.
- Two lanes share no target. Each lane leases its own.

### Lease hygiene

The fleet holds four targets. Six lanes can run at once, so a lease is a shared resource. A lane that keeps one idle starves the others. The manzanas dashboard reads lease rows, so every call carries the same parameters. A lane never picks its own values.

Canonical call. Copy it and change only `<TICKET>` and `<SCREEN>`:

```
manzanas_lease_acquire
  labels: ["ios26"]
  agent_id: "lane-<TICKET>"
  purpose: "<TICKET> <SCREEN> <before|after>"
  ttl_seconds: 900
  wait: false
  reset: "none"
```

The master uses `agent_id: "orch"`. No other value is valid.

Why each field:

- `agent_id` names the lane, so the dashboard reads one row per lane. A tool default such as `manzanas-mcp`, or a bare `agent`, hides which lane holds the target and blocks an audit.
- `purpose` names the ticket, the screen and the side, so a reader knows which still that target serves. `TECH-1672 capture` twice tells nothing, and a duplicate purpose means a duplicate lease.
- `ttl_seconds: 900` fits one capture pass. A long TTL on an idle lane is the whole starvation cause. Renew before it expires only while work continues.
- `wait: false` returns at once with a queue position. Never poll that position.
- `reset: "none"` keeps the target warm. Ask for `erase` only when a stale build confuses the capture, and say why in the report.
- `record: "video"` only for a motion finding. A still pair needs no video.

Rules:

- Hold one target at a time. A second live lease, or a second queue row, is a fault. Release the queue row before a retry.
- **Release the moment the last still lands.** A capture run needs minutes, and a lease holds 900 s. That gap blocks another lane, so release as soon as the frame exists, not at report time.
- Capture in one pass: start the sandbox, capture every row and both sides, stop the sandbox, release, then write the body and attach.
- A lane that must wait reports the queue position and hands the capture to the master. The master leases once and passes the lease id to the lane.
- At report time, prove the release: name the lease id and say `released`.

The master audits the fleet when a lane reports a queue wait above two:
- A failing fleet names the error string in the report. The lane then asks the user before it tries the Android emulator.

### Device ladder

The iOS simulator is the default device. It is not the only one.

| Order | Device | Condition |
|---|---|---|
| 1 | leased iOS simulator on the mini | always try this first |

A stale queue is not a busy fleet. When the queue sits above two for ten minutes and no lane holds a target, the daemon holds orphaned leases. Restart `manzanasd` on the mini, then ask again. `mattgmak@macmini` is the ssh target, and `kill` on the daemon pid clears the queue while its supervisor respawns it.
| 2 | Android emulator on this host | the fleet does not answer, or it returns a black frame |
| 3 | no device | name the gap in the body, and file a ticket |

The fleet call comes first, every time. Run `manzanas_targets` before any other device step. The host on this side is Linux, and `uname` proves nothing about the fleet. A lane that reads `uname`, sees Linux, and stops asking for a simulator is wrong.

A fleet that answers with a booted target ends the search. The Android emulator serves only a fleet error string, and that string goes in the body.

A fallback names four facts in the body: the reason with the fleet error string, the device as
`android-emulator:<avd>`, the bundle check, and the Metro url. Read `reference/evidence.md` for
the detection signals and the preflight commands.

A fallback runs on the lane's own emulator instance and serial. Never point `adb` at a device the
user connected. Use no user phone serial. This holds when you resume or steer a lane onto an `adb`
target.

### Where the evidence lives

One route publishes evidence: `gh pr edit <pr> --attach <file>`. It mints a `user-attachments`
asset and appends the image to the body. The repository keeps no evidence file.

Never use a release asset, a committed file, a raw URL, or an outside image host.

You need `gh` 2.99.0 or later. `scripts/publish-evidence.sh <pr> <folder>` does the uploads.

Write the body text first, then attach last. `gh pr edit --body` replaces the whole body, so a text edit after an attach drops every image.

Read the body back after the attach. A block without a `user-attachments` url fails the gate.

A pull request whose `## Evidence` block holds a release link fails the gate. Send it back.

### A follow-up that changes a proven surface

A follow-up prompt can change a surface that the body already shows. That stale artifact is a
defect, because the reviewer reads proof of older code.

1. Recapture every artifact whose surface the follow-up changed.
2. Remove the stale image from the body, and attach the new one.
3. Name the new head sha beside each artifact.

A block that names an older head than the pull request fails the gate. Send it back to the lane.

An unchanged surface keeps its artifact. Do not recapture a screen that the follow-up did not touch.

## Remote iOS build

Builds run on the Mac mini, never on this host. Read `reference/macos-remote-build.md`.

## 17. Escalate

Ask the user only for these:

- a scope call
- a cost call
- an irreversible action
- an Android emulator or physical device run, because the lane leases an iOS simulator itself
- a change to a contract

Everything else runs without a question.

## 18. Voice

Reply terse. Use Simplified Technical English in every reply, comment, document, and commit message. A commit carries a subject only.

## State flags

Five flags live in one file: `rush`, `code-review`, `work-mode`, `max-active-prs`, and
`max-parallel-lanes`. Each project has its own file, under `<flag-dir>`. The name is
`master-orchestrator-state-flag`, and each line reads `name=value`.

`tcm` reads `/tmp/agent-tmp/tcm/master-orchestrator-state-flag`. `mono` reads
`/tmp/agent-tmp/mono/master-orchestrator-state-flag`. `twc-mind` reads
`/tmp/agent-tmp/twc-mind/master-orchestrator-state-flag`. `scripts/project-detect.sh` picks the
project, so one session holds one flag set.

One wave runs one project. Never mix a tcm ticket and a mono ticket in one wave.

Read the file at session start, before a gate report, and after each wake. Missing values read:
`rush` off, `code-review` off, `work-mode` `standard`, `max-active-prs` 10, and
`max-parallel-lanes` 4.

Use `scripts/state-flag.sh`. No argument prints every flag. `get <name>` prints one value.
`set <name> <value>` writes one value. The `MASTER_ORCHESTRATOR_FLAG` variable overrides the path.

`rush` and `code-review` take `on` or `off`. `work-mode` takes `direct` or `standard`. The
`work-mode` flag picks the flow per change. Read `## Work mode`.

`max-active-prs` and `max-parallel-lanes` take a positive integer. They limit auto-pickup. Read
`### Auto-pickup`.

The `rush` flag decides the wait at the gate. `on` keeps the wave moving and stacks the next
branch. `off` stops at the reported pull request.

The `code-review` flag decides the review spawn. `off` means a lane reports its own gate exits,
and the user reviews in the web interface.

## Work mode

The `work-mode` flag picks the flow for each change. The default is `standard`.

| Mode | Flow per change |
|---|---|
| `standard` | Linear ticket, worktree, lane, branch push, pull request, user merge |
| `direct` | spec in chat, worktree, one lane, local `--no-ff` merge, push |

### standard

Unchanged from today. Read sections 1 to 15. Plan a Linear ticket per change, cut a worktree, and
spawn a lane. Push the branch and open a pull request against `<base>`. The user
merges.

### direct

This mode serves a rapid UI tweak. Take no step that the merge does not need.

This mode is the one exception to `## Grilling`. The master session asks the short questions
itself, because no ticket carries the spec. Keep the exception narrow: one short round, then spawn.

Per change:

1. Ask the short clarifying questions in this session. Wait for the answers.
2. Cut a worktree with `wt switch --create <branch>`, then spawn one `peer` lane.
3. The lane edits, runs the full gate list, and commits on its own branch.
4. Merge with route 2 of `## 8. Merge`, then remove the worktree, kill the lane session, and
   report one line.

A `direct` change writes no Linear record, opens no pull request, and spawns no review. Read
section 13 for the removal and the kill.

Evidence: in `direct` mode a lane captures its own still on its own Android emulator instance of
this host, with no user ask. The still serves visual verification, not a review gate. The lane
looks at the still, states what it sees, and fixes a fault before it reports.

- A direct lane uses its own device only. Lease an iOS simulator through manzanas, or start its
  own Android emulator instance and serial for its own worktree.
- Never run `adb` against a device the user connected. That rule covers install, launch, logcat,
  tap, screenshot, port reverse, and `adb shell`. Name no user phone serial.
- The same rule applies when a resume or steer message points a lane at an `adb` target. Check the
  serial first, and stop when it is a user phone.

- Route: the dev server of the lane worktree, plus the AVD on this host. Read the **Metro port**
  rule in `## Sandbox dev`. Each worktree gets its own port, and `dev:mock` passes it as
  `TCM_METRO_PORT`.
- Still path: `<flag-dir>/evidence/<change>/`. The repository keeps no evidence file.
- `work-mode=standard` keeps the current rule: the lane leases its own iOS simulator through manzanas, and the still goes on the pull
  request.
- Devices: a leased iOS simulator still needs the user ask, in both modes. A change that touches a
  native path still needs a device run that the user approves.

A `direct` lane owns its own sandbox and its own stills.

- The lane starts the sandbox and the dev server for its own worktree, then stops them before it
  reports.
- Each service sits in its own tmux window inside the lane session, never in `bg_bash`. Read
  `## Dev services in a lane`.
- The lane kills every window it opened before it reports, and proves the ports are free.
- The lane reads its own Metro port from `pnpm sandbox:status`, as the **Metro port** rule says. It
  never stops the Metro of another worktree.
- The lane starts its own AVD instance, with its own serial, and captures the stills itself. It
  reads each still and fixes a fault before it reports.
- The lane stops the sandbox it started. It leaves no service behind.
- `work-mode=standard` keeps the old rule: a lane runs neither action.

Commit is part of the change. A direct lane commits its coherent change before it reports. This
also applies in a shared base worktree or on a resumed branch. An uncommitted working tree is a
defect. The lane merges nothing, and it pushes only when the user asks.

The gate list does not change. A direct merge runs `pnpm check-types`, `pnpm biome check --write`,
and the package tests before it merges.

Out of scope: a change that edits a schema, a backend mutation, or a native path. Route that change
to `standard`.

## Sub-commands

`update` rewrites this skill and starts no wave. `reflect` drafts changes from past sessions. Both need the user's approval before a write. Read `reference/subcommands.md`.

`rush [on|off]` sets the `rush` flag. It reads the state with no argument. The default is `off`.

`code-review [on|off]` sets the `code-review` flag. It reads the state with no argument. The
default is `off`, by user ruling on 2026-11-12.

`work-mode [direct|standard]` sets the `work-mode` flag. It reads the state with no argument and
changes nothing. The default is `standard`. Read `## Work mode`.

`max-active-prs [n]` sets the open pull request limit. It reads the value with no argument. The
default is 10.

`max-parallel-lanes [n]` sets the active lane limit. It reads the value with no argument. The
default is 4.

`sandbox-dev up` starts the sandbox and a dev server in the tmux session `sandbox-dev`. Read `## Sandbox dev`.

The profile holds the commands. `tcm` runs `pnpm dev:mock`. `mono` runs `pnpm sandbox:up` and
`pnpm --filter drpom-mobile-app dev:mock --clear`.

`sandbox-dev reset` clears the sandbox data, then seeds fresh rows. Read `## Sandbox dev`.

`wind-down` finds leftover dev children from finished lanes. `wind-down kill` closes the orphans. Read `reference/subcommands.md`.

## Sandbox dev

`sandbox-dev up` starts the sandbox and a dev server in a new tmux session. `sandbox-dev reset` clears the sandbox data and seeds fresh rows. Neither action changes this skill.

Read the sandbox doc of the project before the first command.

| Project | Docs |
|---|---|
| tcm | `docs/agents/sandbox.md`, `docs/agents/sandbox-tailscale.md` |
| mono | `docs/mocked-auth-runbook.md`, `docs/regression-testing-runbook.md` |

Both actions use a worktree of the project. A lane runs neither action on its own, except a `work-mode=direct` lane, which runs both for its own still.

### mono

`mono` holds no root `dev:mock` chain. Start the sandbox, then start the app server in a window of its own.

```bash
pnpm sandbox:up
pnpm sandbox:status
tmux new-session -d -s sandbox-dev -n dev -c "$PWD" 'pnpm --filter drpom-mobile-app dev:mock --clear'
```

The app script is `DRPOM_AUTH_MODE=mock EXPO_NO_DOTENV=1 expo start --dev-client --clear` (`apps/mobile-app/package.json:6`). Metro takes the default port. `sandbox:status` prints `RESTART METRO` after the sandbox allocates new URLs, so start Metro again with `--clear` after that line.

A reset runs `pnpm sandbox:reset`. It reads `.secrets` on the tech-1060 branch. Run `direnv allow` in the worktree when the environment reads empty.

### tcm

### `sandbox-dev up`

The session is `sandbox-dev`. Its first window is `dev`, and that window runs the dev server. The worktree root is the working directory.

```bash
export SANDBOX_LAN=1
export SANDBOX_PUBLIC_ORIGIN=sandbox-host
tmux new-session -d -s sandbox-dev -n dev -c "$PWD" 'pnpm dev:mock'
tmux attach -t sandbox-dev:dev
```

`sandbox-host` is the bare tailnet host name. The repository prints no host name, so the operator supplies it. Add no scheme and no port, because `parsePublicOrigin` adds `http://` (`scripts/sandbox/common.ts:111`). The name must resolve on the tailnet, or the phone cannot reach Metro.

`pnpm dev:mock` runs the full chain. The root script reads `sandbox:status`, starts the sandbox when it is down, then runs `scripts/sandbox/dev-mock.ts`. That script starts `pnpm --filter tcm-app dev:mock -- --host lan`. The app script is `TCM_AUTH_MODE=mock EXPO_NO_DOTENV=1 expo start --dev-client --clear --port $TCM_METRO_PORT` (`apps/tcm-app/package.json:96`).

A public origin also sets `REACT_NATIVE_PACKAGER_HOSTNAME` to the host (`scripts/sandbox/metro-command.ts:28-30`). Metro then prints the tailnet host in its QR line and deep link:

```
Metro: exp+easy-tcm://?__expo_url=http%3A%2F%2F<host>%3A<metroPort>
```

Without the setting, Metro prints the LAN address and a plain `pnpm dev` on the host keeps its default.

Do not write `pnpm dev:mock --filter tcm-app`. The root script passes no filter, and the extra argument reaches `tsx`. The chain sets the filter itself (`scripts/sandbox/metro-command.ts:20`).

**Metro port.** The supervisor reserves five ports at startup and records them in `state.json`. Each worktree gets its own port, and `dev:mock` passes it as `TCM_METRO_PORT`. Read the port with `pnpm sandbox:status`.

A stale process on the Metro port means one action: wait. `pnpm dev:mock` waits for the port itself. Never stop the Metro of another worktree. Never give the app a different port by hand.

**Phone step.** Open the dev-client launcher and tap `Enter URL manually`. Type `<host>:<metroPort>`, for example `sandbox-host:44981`. Add no scheme, because the launcher adds `http://`.

The full deep link reads `easy-tcm://expo-development-client/?url=http%3A%2F%2F<host>%3A<metroPort>` (`docs/agents/envy-android-emulator.md:100`). Send that link with `adb shell am start` on Android.

The tailnet address reaches the phone because Expo runs with `--host lan` (`scripts/sandbox/metro-command.ts:21-23`). Metro then binds every interface. The phone on the same tailnet resolves the bare host name and reaches the port.

`turbo.json:114` lists `REACT_NATIVE_PACKAGER_HOSTNAME` for the `dev` task. The `dev:mock` chain skips Turbo, so the chain sets the variable itself from `SANDBOX_PUBLIC_ORIGIN`.

**Failure.** `up` fails with exit code 1. Read the log path that the command prints, then run `pnpm sandbox:status`. Do not start a second `dev:mock`.

### `sandbox-dev reset`

```bash
pnpm sandbox:reset
```

The command stops the sandbox and clears the Convex deployment directory of this worktree. It then starts the services, pushes the functions, and seeds data (`docs/agents/sandbox.md`, command table).

`pnpm sandbox:seed` replaces the mock auth data and the seeded rows with no wipe (`docs/agents/sandbox.md`, command table). Use it when a stale row only needs fresh values.

Three guards keep the reset local. The CLI call clears the deployment selector with `CONVEX_DEPLOYMENT: ""` (`scripts/sandbox/convex-cli.ts:20`). It sets `CONVEX_SELF_HOSTED_URL` to the local `state.convexUrl`. No script passes `--prod`. `wipeDeployment` refuses a path that is not a plain directory (`scripts/sandbox/common.ts:206-207`).

**Failure.** `reset` fails with exit code 1. Read the log, run `pnpm sandbox:status`, then retry once. Do not delete the deployment directory by hand.

### Local emulator (Android, this host)

Use this route when a still or a manual check comes from the emulator of this host. It needs no tailnet name and no public origin. Drop `SANDBOX_LAN` and `SANDBOX_PUBLIC_ORIGIN` for this route.

Drive the emulator with argent MCP tools first: `argent_list-devices`, `argent_boot-device`, `argent_open-url`, `argent_describe`, `argent_gesture-tap`, `argent_keyboard`, and `argent_screenshot`. Fall back to the `adb` commands below when argent does not answer or lacks the step. Name the fallback in the report.

Boot the AVD in a real tmux window. Never boot it with `bg_bash`, because that job dies with the turn. The window keeps the process and shows the boot log.

```bash
tmux new-window -d -t sandbox-dev -n emu -c "$PWD" \
  "ANDROID_HOME=$SDK ANDROID_SDK_ROOT=$SDK emulator -avd <avd> \
   -no-snapshot-save -gpu swiftshader_indirect -no-audio \
   -no-boot-anim 2>&1 | tee /tmp/agent-tmp/tcm/emulator.log"
```

`$SDK` is the sdk path in `apps/tcm-app/android/local.properties`. The tmux server carries no `ANDROID_HOME`, so the emulator stops with `FATAL | Cannot find AVD system path` when the prefix is absent.

This route runs the lane's own emulator instance only. Never target a device the user connected over `adb`. Add `-s <serial>` to every `adb` call in this section.

Wait for the boot in one blocking command:

```bash
adb -s <serial> wait-for-device && adb -s <serial> shell \
  'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done; echo booted'
```

The emulator reaches the sandbox through `adb reverse` on each loopback port. Read the ports from `pnpm sandbox:status`, then run one rule per port. The app needs the Metro port, the Convex port, the HTTP actions port, the tongue backend port and the mock Clerk port.

```bash
for p in <metroPort> <convexPort> <sitePort> <backendPort> <issuerPort>; do
  adb -s <serial> reverse tcp:$p tcp:$p
done
```

Then start the app on the Metro url:

```bash
adb -s <serial> shell am start -a android.intent.action.VIEW \
  -d "exp+easy-tcm://expo-development-client/?url=http%3A%2F%2F127.0.0.1%3A<metroPort>"
```

An emulator restart drops every rule. Apply them again before the next capture.

Tap the mock-auth fixture in the app when the bundle lands. A cold start returns to the sign-in screen.
