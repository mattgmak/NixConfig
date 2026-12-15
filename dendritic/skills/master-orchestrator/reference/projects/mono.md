# Project profile: mono

Repo `DrPOM-Medical/mono`. `scripts/project-detect.sh` prints `mono` for this tree.
This profile wins over any value in `SKILL.md` or a shared reference.

| Field | Value |
|---|---|
| `<base>` | `staging` |
| `<repo>` | `DrPOM-Medical/mono` |
| `<worktree-root>` | `/home/agent/drpom/mono` |
| `<flag-dir>` | `/tmp/agent-tmp/mono` |
| `<package>` | `drpom-mobile-app`, `@repo/backend`, `dashboard` |
| App folder | `apps/mobile-app` |
| Bundle id | `net.drpom.smartcare` |
| iOS scheme | `app` (workspace `ios/app.xcworkspace`) |
| Device profile | `fleet-lease` |
| Tracker owner | `automation` |
| Mac build tree | `/Volumes/Kingston480GB/mono-build/` |

The base is `staging`. Never `mattmak/staging`, never `main`.

## Host facts

| Fact | Detail |
|---|---|
| Scratch path | Write scratch files under `/tmp/agent-tmp/<project>`. `$TMPDIR` stays empty on this host, so `$TMPDIR/agent-tmp` fails with a permission error. |
| Install exit | `pnpm install` exits 1 on `uniwind: No credentials found` when `~/.config/uniwind/env` holds no token. Run `reference/uniwind-auth.md`, then repeat the install. |
| Uniwind check | `nurse-station#check-types` fails on the same missing token. After the Individual-seat provision in `reference/uniwind-auth.md`, `pnpm check-types` exits 0. |

## `<gate list>`

Run each command from the worktree root. Give one exit code per command.

```bash
pnpm install --frozen-lockfile
pnpm check-types
./node_modules/.bin/biome check --write <each changed file>
pnpm lint:changed <base>
pnpm --filter <package> test:unit
pnpm --filter <package> test:component
```

Mobile also runs `check-types:component`. CI runs it, so a local pass means nothing without it.

A backend change runs `pnpm --filter @repo/backend test` too. A mobile component change runs
`pnpm --filter drpom-mobile-app test:component`.

Call the repo binary, `./node_modules/.bin/biome`. A shell `PATH` copy can be stale, and an old
copy fails on `biome.jsonc` with a false "unknown key" error.

`pnpm run ci` runs lint in advisory mode. It groups faults and exits 0. Run
`pnpm lint:changed <base>` for a hard verdict.

## Warm the cache before push

This project uses a remote turbo cache. A cold upload makes the GitHub run miss every task.
Warm the cache after the last commit, before the push.

```bash
git fetch origin staging
git merge origin/staging
export TURBO_TOKEN=<token>
export TURBO_TEAM=dr-pom-digital-team
pnpm run ci staging
```

The turbo hash reads the merge tree against `origin/staging`. A local base of `main`, or a
branch behind the target, gives hashes that GitHub does not hold.

Re-warm after a rebase, or after the target branch moves.

## Sandbox dev

Use `bun scripts/sandbox/*.ts` through the root scripts.

```bash
pnpm sandbox:up
pnpm sandbox:status
pnpm sandbox:reset
```

The Metro window runs `pnpm --filter drpom-mobile-app dev:mock`. Put `--clear` on the command.
After a sandbox URL change, stop Metro and start it again.

## Device evidence

`fleet-lease`, with no ask. This profile overrides the "never auto-run sim tooling" rule in
`apps/mobile-app/AGENTS.md`.

A lane leases its own iOS simulator through the manzanas tools on the Mac mini, then captures
one still per changed screen. Read `reference/evidence.md`, which applies as written. The
Android emulator fallback follows the same order and the same rule.

A native-layer change needs a dev sim client from the Mac mini build. Read
`reference/macos-remote-build.md`.

Dashboard stills use bladebro. Read `reference/evidence.md`, section `### Dashboard stills`.

## Tracker

`automation` owns `In Review` and `Done`. The lane sets `In Progress` with assignee `me`, and
nothing more.

Linear PR automation moves the ticket when the pull request links. Never set `In Review`,
`Done`, `RC` or `In Prod` by hand. Report a broken link instead.

## Ticket comments

One comment per ticket. A correction edits that comment, and it never starts a second one. Read
the comment back before you report, so the ticket holds one current record.

## Area docs

A lane reads the area doc before its first edit.

| Tree | Doc |
|---|---|
| Backend, Convex, RLS | `packages/backend/AGENTS.md` |
| Mobile | `apps/mobile-app/AGENTS.md` |
| Dashboard | `apps/dashboard/AGENTS.md` |

Convex code also reads `packages/backend/convex/_generated/ai/guidelines.md` first.

## Human review replies

A human review comment waits for the user. Never post a reply to it on your own.

Draft the reply, show it in the session, and post it only after the user approves the text.
Save each draft under `<flag-dir>/review-replies/<pr>-<thread id>.md` so a later turn can
reuse it.

Show the draft in nvim, in a new window of the user's tmux session, before you ask for
approval. One window holds every draft for that pull request.

Run `ste_lint` on the draft text before the write. A hard fault stops the write.

```bash
tmux new-window -t mono_staging -n <pr>-replies -c <flag-dir>/review-replies "nvim <draft> [<draft>]"
```

Never resolve a review thread. The reviewer resolves it, or the user does.

An approval names the text, or asks for a change. A change returns to the draft. Nothing
reaches GitHub before that word.

A CodeRabbit inline thread stays automatic: the lane replies once, as section `## Review
threads` of `SKILL.md` says. The approval gate covers human reviewers only.

## Mac build

`/Volumes/Kingston480GB/mono-build/` holds `repo`, `DerivedData`, `store`, `logs`,
`artifacts` and `npm-global`. The first build creates the tree. Read
`reference/macos-remote-build.md`.
