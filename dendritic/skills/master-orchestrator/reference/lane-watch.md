## Lane watch

The `pr-monitor-pi` extension holds the loop. It polls GitHub out of band, so a
model turn costs nothing while a lane works.

Start one monitor per pull request, in the same turn as the lane push:

```text
pr_monitor { action: "start", pr: "<owner>/<repo>#<n>", autoMerge: false }
```

A report covers a new head, a failed check, a conflict, a review, a comment, the merge, the close, and an idle reminder.

| Report | Action |
|---|---|
| merge conflict | give the lane the rebase steps at once |
| CI failure | give the lane the failed check names and the commit |
| new review thread | read the thread, send the finding with its path and line |
| review asks for changes | same as a thread, one finding per steer |
| merged | clean up, then unstack the requests above it |
| closed with no merge | ask the user |
| idle reminder | read the gate state, then act or report at the gate |

### Rules

- One monitor per pull request. Never two for one.
- The master starts the monitor in the same turn the lane starts work, so a long wait wakes the master.
- The master starts every monitor. A lane starts none, because the wake steers
  the session that owns the monitor.
- A monitor lives in memory. A `/reload`, a session new, resume, or fork clears
  it. Restart the monitor for each open pull request in the same turn.
- `autoMerge` stays `false`. The user merges.
- A report names people and facts. It quotes no comment body. Read the thread
  before you steer.
- The monitor adds an `agent-ready` label when CI is green, the pull request is
  mergeable, and every reply carries its reply prefix. The flow does not gate on
  that label. Section 5 checks the head sha and the gate exits.
- A lane that starts a follow-up on a pull request removes the label first:
  `gh pr edit <n> --remove-label agent-ready`. Do that before the first edit, so
  a reader never sees a ready label over work in progress. The monitor adds it
  back only when the new head reads green. Add this line to every follow-up steer.
- The master also removes the label in the same turn it steers a lane onto a
  pull request: `gh pr edit <n> --remove-label agent-ready`. A capture pass, a
  merge of the base, or a thread round is work in progress, so no ready label
  stays up.
- `BEHIND` and `BLOCKED` carry no report. Read both by hand after every report:

```bash
gh pr view <n> --json mergeable,mergeStateStatus,reviewDecision,headRefOid
```

- A report is a trigger, not a verdict. Read the gate state before you report a
  ticket at the gate.
- Set `idleReminderMinutes` to 25 or less. The default 25 sits under the prompt
  cache lifetime, so a reminder does not wake a cold request.

### Config

Config lives at `~/.config/pr-monitor/config.json`, linked from `dendritic/home-modules/pi-coding-agent/pr-monitor/config.json`. A trusted project can override it in `.pi/pr-monitor.json`.

Keep `autoMerge` false in both files. The user merges.

| Key | Value |
|---|---|
| `autoMerge` | `false` |
| `pollIntervalSeconds` | 30 |
| `idleReminderMinutes` | 25 or less |
| `ignoreCommentTag` | the prefix the lane replies carry |

### Fallback

`scripts/watch-wave.sh` and `scripts/watch-lanes.sh` stay for a wave that needs
one job over many branches, and for a host without the extension. The job holds
the loop, and its line table is unchanged: `PR_OPEN`, `CONFLICT`, `BEHIND`,
`BLOCKED`, `CIFAIL`, `FOUND`, `REVIEW`, `CLEAN`, `PENDING`, `MERGED`, `CLOSED`,
`DONE`, `TIMEOUT`.

The job ends the moment a line needs you. Restart it after you act on the line.
Read the three gate states by hand after a wake.

Never poll by hand, never sleep, never tail a log.

### Background gates

`bg_bash` stays the master's tool for a long command, and for the fallback watch.
A lane runs a long gate in the foreground with `timeout` 900 or more.

Several long commands at once need one `worker` subagent per command. `bg_bash`
is never a lane tool, because a lane that runs it ends its turn and the job dies.
