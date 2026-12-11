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

```bash
python3 - <<'EOF'
import re, os
tok = re.search(r"^TOKEN (\S+)$", open("/tmp/agent-tmp/uniwind/login.log").read(), re.M).group(1)
d = os.path.expanduser("~/.config/uniwind"); os.makedirs(d, exist_ok=True)
p = os.path.join(d, "env")
open(p, "w").write(f'export UNIWIND_AUTH_TOKEN="{tok}"\n')
os.chmod(p, 0o600)
EOF
```

`/home/agent/drpom/tcm/.envrc` sources that file. It sits above the repo, so no tracked path carries the secret.

## Confirm

```bash
node node_modules/uniwind/scripts/postinstall.js
```

`Uniwind Pro 1.9.0 is already installed.` means the worktree already held the engine, so the run proves nothing about the token. To force a real fetch, remove `node_modules/uniwind-pro` in that worktree and run the postinstall again.

## Restore from a sibling worktree

A worktree can borrow the engine when auth is not the point of the task. Copy, never symlink: a symlink resolves a second React and fails about six suites.

```bash
cp -a <sibling>/node_modules/uniwind-pro <worktree>/node_modules/
```

`node_modules` stays gitignored, so the worktree reports clean.
