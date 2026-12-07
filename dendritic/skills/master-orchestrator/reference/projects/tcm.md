# Project profile: tcm

Repo `DrPOM-Medical/tcm`. `scripts/project-detect.sh` prints `tcm` for this tree.
This profile wins over any value in `SKILL.md` or a shared reference.

| Field | Value |
|---|---|
| `<base>` | `mattmak/staging` |
| `<repo>` | `DrPOM-Medical/tcm` |
| `<worktree-root>` | `/home/agent/drpom/tcm` |
| `<flag-dir>` | `/tmp/agent-tmp/tcm` |
| `<package>` | `tcm-app` |
| App folder | `apps/tcm-app` |
| Bundle id | `net.drpom.easy-tcm` |
| iOS scheme | `app` |
| Device profile | `fleet-lease` |
| Tracker owner | `agent` |
| Mac build tree | `/Volumes/Kingston480GB/tcm-build/` |

## `<gate list>`

Run each command from the worktree root. Give one exit code per command.

```bash
pnpm install
pnpm check-types
pnpm biome check --write <each changed file>
pnpm --filter <package> test
```

## Warm the cache before push

None. This project runs no remote turbo cache.

## Sandbox dev

`sandbox-dev up` starts `pnpm dev:mock` in the tmux session `sandbox-dev`. Read the
`## Sandbox dev` section of `SKILL.md`, which this profile owns.

Metro takes a port per worktree from `pnpm sandbox:status`. Set no port by hand.

## Device evidence

`fleet-lease`. `reference/evidence.md` applies as written. A lane leases its own target
through manzanas and asks nothing.

## Tracker

The agent writes every state. Read section 15 of `SKILL.md`.

## Mac build

`/Volumes/Kingston480GB/tcm-build/` holds `repo`, `DerivedData`, `store`, `logs`,
`artifacts` and `npm-global`. Read `reference/macos-remote-build.md`.
