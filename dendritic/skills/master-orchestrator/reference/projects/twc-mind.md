# Project profile: twc-mind

Repo `DrPOM-Medical/twc-mind`. `scripts/project-detect.sh` prints `twc-mind` for this tree.
This profile wins over any value in `SKILL.md` or a shared reference.

TWC-MIND App 2. Tender T2627-002. The tender text is `docs/tender/T2627-002-app2-tender.md`.

| Field | Value |
|---|---|
| `<base>` | `mattmak/staging` |
| `<repo>` | `DrPOM-Medical/twc-mind` |
| `<worktree-root>` | `/home/agent/drpom/twc-mind` |
| `<flag-dir>` | `/tmp/agent-tmp/twc-mind` |
| `<package>` | none yet. Workspace packages live under `packages/` |
| App folder | none yet. Apps land under `apps/` |
| Device profile | `fleet-lease` |
| Tracker owner | `agent` (repo ticket files) |
| Mac build tree | `/Volumes/Kingston480GB/twc-mind-build/` |

The main checkout sits at `/home/agent/drpom/twc-mind/twc-mind`. A worktree sits beside
it at `/home/agent/drpom/twc-mind/twc-mind.<branch>`. Read the path from the `wt` output.

## Toolchain

Run every command inside `devenv shell` (direnv does this on entry). The shell pins node
24.21.0, pnpm 10.34.7, jq, and puts `node_modules/.bin` on PATH.

Vite+ (`vp`) owns lint, format, typecheck, test, build, and package management. `vp` wraps
pnpm and reads the `packageManager` pin, so call `vp` directly and never call `pnpm`,
`tsc`, `eslint`, or `prettier` in a lane.

```bash
vp install
vp check
vp check --no-fmt --no-lint   # typecheck only
vp test run --project unit
```

Root `package.json` scripts call the same `vp` commands, and `build` and `typecheck`
use Turborepo (`turbo run`). `turbo.json` holds the task graph. `turbo` reads
`TURBO_TOKEN` and `TURBO_TEAM` for the remote cache. The scripts stay for CI and humans.

## Code style self-check

Read `docs/agents/code-style.md`. Before the first push and after each review fix push, the lane
audits the full diff against the code-style file:

- No forwarding wrapper functions. Call the original directly.
- No explicit `Result.ok<T, E>` or `Result.err<T, E>` generics that type check without them.
- Defect invariants use `panic(message, cause)`. No plain `Error` throw or rejection.
- No comment that repeats the code, its name, its type or a message.
- Collapse repeated match branches with the same body.

The lane names the self-check result in its report. The master checks the diff for these rules
at each lane report, including after review fixes.

## `<gate list>`

Run each command from the worktree root. Give one exit code per command.

```bash
vp install
vp check
vp check --no-fmt --no-lint
vp test run --project unit
```

Add `vp test run --project integration` only when the diff touches an adapter that needs
Postgres or Redis, and name the service in the report.

## Warm the cache before push

Run the local CI sequence from the worktree root after the last commit and before every push. It matches `.github/workflows/ci.yml` and warms the Turborepo remote cache.

```bash
ultracite doctor
vp check
vp test run --project unit
bun test packages/infrastructure/telemetry packages/infrastructure/telemetry-noop packages/infrastructure/telemetry-otel-bun packages/infrastructure/persistence-bun-postgres/tests/unit
turbo run typecheck
```

Run `turbo run typecheck` with `TURBO_TOKEN` and `TURBO_TEAM` from the environment. It fills the remote cache for CI. Never write a secret value to a log. Run this sequence again after a rebase or after the base branch moves. Do not push until the sequence completes.

## Tracker

Hybrid. Read `docs/agents/issue-tracker.md`.

- The repo ticket under `docs/tickets/app2/NN-<slug>.md` owns the work state.
  The lane writes `**Status:**` in that file. Open = `ready-for-agent`, running =
  `in-progress`, PR open = `in-review`, done = `resolved`.
- Linear (team TECH, project TWC-MIND App 2) is the human funnel only. Agents never poll
  it. A Linear issue enters the repo through `/promote-ticket` only.
- Append a PR url under `## Comments` when the PR opens.
- GitHub review labels follow `docs/agents/pr-review-labels.md`. Keep one label on the PR:
  `agent-wip` while lane work runs on the PR (new push, CI fix, review fix, human
  suggestion), `needs-human-review` only when the work stops and CI passes.
  Switch labels with `gh pr edit <n> --add-label needs-human-review --remove-label agent-wip`.
  `pr_monitor mark_ready` adds only `needs-human-review`, so remove `agent-wip` in the same turn.
- On close, comment the commit or PR link on the linked `Linear: TECH-123` issue. Do not
  edit Linear state by hand after promotion.
- The spec owns behaviour. The ticket owns the work: scope, blockers, and requirement ids.
  Do not copy requirement text into a ticket body.

## Auto-pickup

Read `docs/agents/issue-tracker.md` before picking work. Pick only a `ready-for-agent` ticket when every listed blocker is `resolved`. Pick order is Tier 1, then Tier 2, then Tier 3, then lowest ticket number. A ticket that a human names for priority overrides this order at the next open slot. Never pick a blocked, `needs-info` or `ready-for-human` ticket unless a human names it.

## Spec layer

`openspec/` holds behaviour. Run `pnpm openspec <command>`. The skills live in
`.agents/skills/`. Start with `skill-router`.

## Sandbox dev

`sandbox-dev up` starts `pnpm dev:mock` in the tmux session `sandbox-dev`. Read the
`## Sandbox dev` section of `SKILL.md`, which this profile owns.

Metro takes a port per worktree from `pnpm sandbox:status`. Set no port by hand.

## Device evidence

`fleet-lease`. `reference/evidence.md` applies as written. A lane leases its own target
through manzanas and asks nothing. Use `ssh mattgmak@macmini` for simctl and native
builds that manzanas does not expose. Never report that no iOS build host exists
without checking both routes. Upload evidence with `gh pr edit --attach`, then put
only the attached URLs inside the table cells. The PR body holds no local path.

## Mac build

`/Volumes/Kingston480GB/twc-mind-build/` holds `repo`, `DerivedData`, `store`, `logs`,
`artifacts` and `npm-global`. Read `reference/macos-remote-build.md`.

## Repo rules the lane must read

Read `AGENTS.md` in the worktree before the first edit. Key rules:

- pnpm only. No npm or yarn.
- Prose in Simplified Technical English. `.ste.json` softens the length rules.
- Agent instruction edits follow `.agents/skills/writing-for-agents/SKILL.md`.
- Tender clauses come first. M clauses are mandatory.
- Commit subject only. No body, no trailers.
