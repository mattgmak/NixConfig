# Uniwind Pro auth on this host

The `uniwind` postinstall provisions the Pro CSS engine. It throws `No credentials found` when the token is absent and the OS keyring holds no entry. This host cannot unlock a keyring, so the env token is the only path here.

Read this when a gate stops on `uniwind: No credentials found`, or when `pnpm install` fails inside the postinstall.

## The lookup order

`node_modules/uniwind/pre/postinstall/index.js` reads two sources, in this order:

```js
const maybeCICDToken = process.env[UNIWIND_AUTH_TOKEN]
if (maybeCICDToken) return await downloadFromCI(maybeCICDToken)
const { keyring } = await import('@zowe/secrets-for-zowe-sdk')
const matchingCredentials = await keyring.findCredentials('UniwindPro')
if (matchingCredentials.length !== 0) return await downloadFromCLI(matchingCredentials.at(0))
throw new Error('No credentials found')
```

The var name is `UNIWIND_AUTH_TOKEN`. The postinstall error prints only its tail, as `n_AUTH_TOKEN`.

## The two license seats bring two download paths

`downloadFromCI` fetches `/uniwind-pro/ci/{version}/{token}`. That path needs a CI/CD seat bound to the account. An Individual seat returns 400 with `Access denied: You don't have permission to install this package`.

`downloadFromCLI` fetches `/uniwind-pro/cli/{handle}/{project}/{version}/{token}`. The Individual seat owns that path. On this host the env var wins the lookup first, so the postinstall tries `/ci/` and fails. Call `downloadFromCLI` yourself instead.

## Why the keyring path fails here

`@zowe/secrets-for-zowe-sdk` ships `keyring.linux-arm64-gnu.node`. The Linux backend writes only to an unlocked secret-service collection. A probe on this host returns:

```
FAIL [keyring] "glib" library returned an error:
"Cannot create an item in a locked collection"
```

`gnome-keyring-daemon --unlock` cannot create that collection without a GUI session. It calls `org.gnome.keyring.SystemPrompter`, which exits 1 under SSH. An SSH login does not change this. The transport is not the blocker.

`xdg-open` is missing on this host too, so `login()` dies at `open(authUrl)` before it prints the URL.

## Get a token

The CLI stores the token in the keyring, so `npx uniwind login` cannot finish here. Capture the token earlier in the flow, at the SSE step:

1. Run `/tmp/agent-tmp/uniwind/login-capture.mjs` under `bg_bash`. It mirrors `pre/cli/commands.js` `login()` without `open()` and without the keyring write. It posts `https://cdn.uniwind.dev/github/session`, then reads the value back from `login.log`.
2. Give the user the `AUTH_URL` line. They authorize it in a browser on another machine.
3. GitHub returns the token over `/session/ping?state=…`. The job exits 0 and logs `HANDLE <handle>` and `TOKEN <jwt>`.

The token is a JWT. `pre/cli/utils.js` runs `jwtDecode` on it, and `downloadFromCI` sends it as `Authorization: Bearer`.

## Install the token

This host holds no `python3`, so use the shell:

```bash
tok=$(rg -o '^TOKEN (\S+)' -r '$1' /tmp/agent-tmp/uniwind/login.log | head -1)
mkdir -p ~/.config/uniwind && umask 077
printf 'export UNIWIND_AUTH_TOKEN="%s"\n' "$tok" > ~/.config/uniwind/env
chmod 600 ~/.config/uniwind/env
```

`/home/agent/drpom/tcm/.envrc` sources that file. It sits above the repo, so no tracked path carries the secret.

## Provision the engine with the Individual seat

Run the helper from the worktree root:

```bash
. ~/.config/uniwind/env
node <skill>/scripts/uniwind-cli-install.mjs "$PWD"
```

It calls `downloadFromCLI` with handle `DrPOM`. The line `Fetching v<version> for project "<name>"...` then `done` means the download and checksum check passed.

## Confirm

```bash
pnpm --filter nurse-station check-types
pnpm check-types
```

Both exit 0 with the engine in place. Before the engine, `nurse-station#check-types` fails on `className` missing from `react-native` `Text` props.

## Restore from a sibling worktree

A worktree can borrow the engine when auth is not the point of the task. Copy, never symlink: a symlink resolves a second React and fails about six suites.

```bash
cp -a <sibling>/node_modules/uniwind-pro <worktree>/node_modules/
```

`node_modules` stays gitignored, so the worktree reports clean.
