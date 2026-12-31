# Uniwind Pro auth on this host

Uniwind Pro uses the Individual seat. Authenticate with the Individual login flow and token.
This host cannot unlock the OS keyring, so the token file is the only path here.

Read this when a gate stops on `uniwind: No credentials found` or the Pro engine is missing.

## The token

The var name is `UNIWIND_AUTH_TOKEN`. The postinstall error prints only its tail, as `n_AUTH_TOKEN`.

The CLI stores the token in the keyring, so `npx uniwind login` cannot finish here. Capture the
token earlier in the flow, at the SSE step:

1. Run `/tmp/agent-tmp/uniwind/login-capture.mjs` under `bg_bash`. It mirrors
   `pre/cli/commands.js` `login()` without `open()` and without the keyring write. It posts
   `https://cdn.uniwind.dev/github/session`, then reads the value back from `login.log`.
2. Give the user the `AUTH_URL` line. They authorize it in a browser on another machine.
3. GitHub returns the token over `/session/ping?state=…`. The job exits 0 and logs
   `HANDLE <handle>` and `TOKEN <jwt>`.

The token is a JWT. `pre/cli/utils.js` runs `jwtDecode` on it, and the helper sends it as
`Authorization: Bearer`.

## Install the token

This host holds no `python3`, so use the shell:

```bash
tok=$(rg -o '^TOKEN (\S+)' -r '$1' /tmp/agent-tmp/uniwind/login.log | head -1)
mkdir -p ~/.config/uniwind && umask 077
printf 'export UNIWIND_AUTH_TOKEN="%s"\n' "$tok" > ~/.config/uniwind/env
chmod 600 ~/.config/uniwind/env
```

`/home/agent/drpom/tcm/.envrc` sources that file. It sits above the repo, so no tracked path
carries the secret.

## Provision the engine

Run the helper from the worktree root:

```bash
. ~/.config/uniwind/env
node <skill>/scripts/uniwind-cli-install.mjs "$PWD"
```

It calls `downloadFromCLI` with handle `DrPOM`. The line `Fetching v<version> for project "<name>"...`
then `done` means the download and checksum check passed.

## Confirm

```bash
pnpm --filter nurse-station check-types
pnpm check-types
```

Both exit 0 with the engine in place. Before the engine, `nurse-station#check-types` fails on
`className` missing from `react-native` `Text` props.

## Restore from a sibling worktree

A worktree can borrow the engine when auth is not the point of the task. Copy, never symlink: a
symlink resolves a second React and fails about six suites.

```bash
cp -a <sibling>/node_modules/uniwind-pro <worktree>/node_modules/
```

`node_modules` stays gitignored, so the worktree reports clean.
