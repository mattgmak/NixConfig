## 16. UI and sandbox evidence

A pull request that changes app UI carries visual proof. A pull request that changes Convex backend code or app logic carries sandbox proof. Never open the review without it.

Every app UI change carries evidence before the review opens. A small change takes no exception: a badge, a chip, or a copy line still needs one artifact per changed screen.

Capture it from the real app on a leased simulator, built on the mini. Embed it in the pull request body as an inline image. Never use a GitHub release, a release asset, or a release download link. A pull request without that block waits at the gate, and the body names the missing artifact.

### Who leases the target

The lane leases it through the manzanas MCP server. The lane asks no permission, and the orchestrator runs no simulator command. Use `ssh mattgmak@macmini` for simulator commands and native builds that manzanas does not expose. Check both routes before you report an iOS gap.

| Step | Tool |
|---|---|
| list the fleet | `manzanas_targets` |
| claim a target | `manzanas_lease_acquire` with `labels: ["ios26"]` |
| renew before expiry | `manzanas_lease_renew` |
| install, launch, stop | `manzanas_app` |
| read the screen | `manzanas_ui_tree` |
| tap, type, scroll | `manzanas_tap_element`, `manzanas_type_into_element`, `manzanas_scroll_to_element` |
| wait, never sleep | `manzanas_wait_for_element`, `manzanas_wait_tree_stable` |
| take a still | `manzanas_screenshot` |
| export the journal | `manzanas_journal_export`, `run_id` = `lease_id` |
| free the target | `manzanas_lease_release` |

A lane that reaches an emulator fallback asks the user first, and names the fleet error string.

| Change | Evidence |
|---|---|
| static element, layout, or copy | one screenshot per changed state |
| dynamic or behaviour change | one clip of 20 seconds or less |
| Convex schema, query, mutation, or action | one sandbox run that exercises the change, with its result |
| app logic without a visible surface | one sandbox run that shows the new value or path |
| both UI and logic | every artifact above |

An evidence run reuses the dev client already on the simulator when its native fingerprint matches the tree. Build only on a mismatch. The method sits in `reference/macos-remote-build.md`.

### Device ladder

Try each device in this order. Stop at the first one that works.

1. Leased iOS simulator on the mini. This route is the default.
2. Android emulator on this host. Use it only when the fleet does not answer.
3. No device. Name the gap in the body and file a ticket.

A fallback to the Android emulator needs four things in the report and in the body:

- the reason, with the fleet error string verbatim
- the device name, as `android-emulator:<avd>`
- the bundle check, one word drawn from this head
- the Metro url that the app reached

Name the route in the Evidence block. A reviewer must know which device drew the frame.

A lane never runs `adb` against a phone the user connected. Capture from the lane's own emulator instance and serial. This applies when a resume or steer message names an `adb` target: check the serial first, and stop when it is a user phone.

Driving the device uses argent MCP tools first, on both device routes. Use
`argent_list-devices`, `argent_describe`, `argent_gesture-tap`, `argent_keyboard`,
`argent_await-ui-element`, and `argent_screenshot`. Fall back to `adb` only when argent
does not answer or lacks the step. Name the fallback and the reason in the report.
Manzanas still owns the iOS lease, app install, and evidence still.

### Dashboard stills

The dashboard is a web app, so it takes no simulator. Drive it with the bladebro MCP server, which carries its own Chromium. A lane needs no local Chrome binary and installs no browser package.

| Step | Tool |
|---|---|
| open a page and read it | `bladebro_see` with `url` and `mode="content"` |
| click, type, press | `bladebro_act` |
| run a multi-step plan | `bladebro_run` |
| manage tabs, cookies, storage | `bladebro_state` |
| take the PNG | `bladebro_vision` |

Read the server instructions once with `mcp({ instructions: "bladebro" })`.

The lane starts its own dashboard dev server and the sandbox first. The sign-in page lists the sandbox users, and the code is `424242`.

A form warning needs a typed value, not a seeded row. Type the value that breaks the rule, then capture the warning. Do not write that value to the database, because a migration can rewrite it.

Every dashboard still comes from a bladebro call. A puppeteer or Playwright script is a fault,
and the report names it. The Evidence field names the tool and the screen, for example
`bladebro_vision` on `/clients`.

### Evidence debt

A capture can fail for a reason no lane can repair: the fleet holds no free target, or one target's accessibility bridge is dead. Do not hold the pull request for it. Take these steps:

1. Try a second target before you call the fleet dead. A bridge fault belongs to one target, not to the host. On 2026-12-01 `slim-1` failed every `manzanas_observe` call while `slim-2` returned a tree.
2. Skip the capture after two failed targets. Name the error string verbatim in `## Evidence`, and say which screen holds no still.
3. Report the debt to the orchestrator in one line: pull request number, screen, and the error string.
4. Open the pull request anyway. A missing still never blocks the review.

A lane started only to capture debt reuses the branch worktree. It leases a target, runs `scripts/preflight-evidence.sh`, captures each named screen, publishes with `scripts/publish-evidence.sh`, and reports. A later push keeps the older attachments, because an attach appends to the body.

| Signal | Action |
|---|---|
| `/v0/healthz` answers 200, and `ui_tree` returns a tree | stay on the simulator |
| `ui_tree` fails with `accessibility bridge not ready`, and a second target returns a tree | use the second target |
| `ui_tree` fails on two targets with `A required tool is missing on the daemon host` | skip the capture, name the error, record the debt |

### Repair a target

#### The simctl trap

Three capture lanes died at the 2 h cap on 2026-12-02 with one still between them. Each sat inside a long `simctl` or `find` call. Six rules carry the fix.

| Do | Not |
|---|---|
| read the bundle id from the project profile, for example `net.drpom.easy-tcm` | a `find` for `*.app` |
| `xcrun simctl get_app_container <udid> <bundle id>` | `simctl listapps`, which wedges |
| `ssh macmini 'perl -e "alarm 120; exec @ARGV" xcrun simctl ...'` | an unbounded call, since macOS ships no `timeout` |
| kill the wrapper script, then read the log tail | killing a `simctl` call inside boot or install, which leaves stale `Booted` state |
| read Metro's port from the `pnpm dev:mock` log | a `ps` sweep for the port |
| `manzanas_type_text` on a tapped field, or a deep-link value | `simctl pbcopy`, which segfaults on `slim-3` |
| `xcrun simctl io <udid> screenshot` as the first fallback | a still that waits on the accessibility tree |

A capture finishes inside 45 minutes. Past that, record the debt and report.

The bridge fault lives inside one simulator's accessibility server, so the host stays healthy. Repair it in this order. Run each command over `ssh mattgmak@macmini` and pass the UDID.

0. Read `state` in `~/Library/Developer/CoreSimulator/Devices/<udid>/device.plist` first: `1` reads Shutdown and `3` reads Booted. A stale `3` makes boot, erase and install refuse, and every later call queues. Correct it with `/usr/libexec/PlistBuddy -c "Set :state 1" <plist>` while the service is stopped.

   Then reboot the target before the first capture, every time. A target that sits idle loses its bridge. `xcrun simctl shutdown <udid>`, then `xcrun simctl boot <udid>`, then `xcrun simctl bootstatus <udid> -b`. A fresh target answers on the first `observe` call.
1. Re-read the tree after the reboot. `slim-1` healed this way on 2026-12-01.
2. `xcrun simctl erase <udid>` before the boot, when the reboot leaves the fault. Erase drops the installed dev client, so the next lane installs again. `slim-4` needed this step on 2026-12-01.
3. `xcrun simctl delete <udid>`, then `xcrun simctl create slim-3 com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro com.apple.CoreSimulator.SimRuntime.iOS-26-5`. Take ownership of the new UDID and boot it. `slim-3` needed this step on 2026-12-01.
4. Stop the orphan sim-internal daemons. Each failed boot leaves one copy of `runningboardd`, `syslogd` and `notifyd`. A stale `runningboardd` owns the job registry, so SpringBoard never starts and the boot waits forever. 17 copies cost 40 minutes on 2026-12-07.

```bash
ps -eo args | grep -c "/CoreSimulator/Volumes/iOS_[0-9]*/"
pkill -9 -f "/CoreSimulator/Volumes/iOS_"
pkill -9 -f launchd_sim
killall -9 com.apple.CoreSimulator.CoreSimulatorService
```

On 2026-12-01 three of four targets failed with `A required tool is missing on the daemon host` inside two hours. Each healed through the ladder above.

A `bootstatus -b` call can run past ten minutes on a fresh device. Give the command a long timeout and read the tail. Run the erase or the delete through `bg_bash` when the timeout would hold the turn open.
| `ui_tree` fails with `accessibility bridge not ready`, and the screenshot reads black | go to the Android emulator |
| `ssh mattgmak@macmini 'stat -f%Su /dev/console'` prints `root` | the mini holds no GUI session. Ask the user to log in, then go to the Android emulator |

Before you fall back, check the host has a device:

```bash
command -v adb emulator
ls ~/.android/avd
```

An AVD from an older ticket works. Give it a fresh wipe only when the client fingerprint mismatches.

An Android frame is a fallback, never the default. Report it as a fallback so the user knows the proof came from a second device.

### Preflight, before any capture

Run `scripts/preflight-evidence.sh` in the worktree. It prints the head, the branch, and the Metro that serves this worktree. A `FOREIGN` line names another checkout, and the device then proves nothing.

Paste these four lines in the report before the first capture:

| Check | Pass condition |
|---|---|
| lease | id, TTL left, device, from `manzanas_lease_acquire`, and the client installed from this head |
| bundle | one visible word drawn from this head, then reverted |
| tools | dev Tools button off, or the gear bubble clear of the header |
| tap | the a11y tree reports points, so a pixel tap is 3x |

A Metro from another checkout cost one lane a whole session. The dev bubble cost another lane a false fault, one code change and one revert. Neither trap costs more than one command to check.

### Capture the whole set in one turn

One still per turn took 6 h 39 min for 5 frames. Work the set instead:

1. Keep one lease for the whole set, and drive the app from state to state without a restart.
2. Capture each frame and name it `<ticket>-<n>-<state>.png` as you go.
3. Upload every file with `scripts/publish-evidence.sh <pr> <folder>`. It runs `gh pr edit --attach` per file, so GitHub mints a `user-attachments` asset and appends the image to the body. Nothing is committed.
4. Release the lease only after the script prints its count and the body holds the images.

Reuse one lease per wave. Do not erase a simulator unless the client fingerprint mismatches. A TTL of 3600 s covers one set of frames.

A still proves the change only when the changed surface works. An error screen is no proof. Recapture it, or name the gap in the body and file a ticket for it.

### Two sides, two commits

The Before side renders the merge base. The After side renders the pull request head. Nothing else counts as a pair.

A pair that shows one feedback round against the next proves nothing about the change, because both sides already carry the lane's work.

| Cell | Commit |
|---|---|
| Before | merge base, before the lane touches the tree |
| After | the head the pull request points at |

The head moves when a lane rebases or answers a review. Recapture the After side, or name the older head in that cell and state that the surface renders the same.

### One row per changed screen

A row earns its place only when the screen differs between the two cells. A row that needs the words "no visible change" or "unchanged by this pass" leaves the table.

A state that exists only after the change keeps its row. Its Before cell reads "not captured at base" with the reason, because a new state has no base to render.

### The comparison table is fixed

Every lane publishes its pair in one Markdown table. No prose list, no bare image links, no figure under a paragraph. A reviewer compares without scrolling.

```
| Screen | Before `<merge-base sha>` | After `<head sha>` |
| --- | --- | --- |
| <screen name>, <state> | <one short verdict><br>![before](<asset url>) | <one short verdict><br>![after](<asset url>) |
```

Rules:

- One row per changed screen. The row name carries the state when the state matters, as in `Home, empty inbox`.
- The verdict leads the cell, before the still, in three to eight words. `30 pt` against `46 pt`. `card holds 目前沒有未讀通知` against `card gone, caption in its place`.
- The header names both commits in its own column titles. A reader sees base and head without reading prose.
- A still sits inside its cell. An image after the table fails this rule, because the table then holds text only.
- A third column exists only for a genuine third state, never for a mid-branch commit.
- A Before cell with no base state reads "not captured at base" plus the reason, and the row keeps its After still.
- The table holds no local path, no `/tmp` name, and no untracked file name.
- Both sides hold the same resolution and the same aspect. One target, one device class, one orientation, so a cell overlays the other and a reader sees the change alone. A pair from two devices fails, even when both run iOS 26.
- The body names the resolution once, as `402 × 874 pt`.
- Crop or scale neither side. If a still needs a crop to be readable, capture both again at the same crop.

### Bundle reach

iOS App Transport Security refuses plain `http` to a tailnet name. The client then never reaches Metro, and every still shows a stale bundle.

| Route | Command |
|---|---|
| tunnel | `ssh -R 42757:localhost:42757 macmini` and open `http://localhost:42757` |
| check | the dev menu prints `Connected to <url>`, and `/proc/<pid>/cwd` names this worktree |
| tap | a point tap misses a switch or a pill, so use the element tap from the a11y tree |

Steps for UI:

1. Lease a simulator with the manzanas MCP tools. Use `ssh mattgmak@macmini` for simctl and native build commands. Ask nothing.
2. Start the sandbox and read the origin rule in `docs/agents/sandbox.md`.
3. Install the dev client. Launch the app.
4. Drive the screens with argent MCP tools on the leased device, then fall back to `adb` only if argent fails. Record the trigger twice: before and after.
5. Keep a working copy under `/tmp/agent-tmp/<project>/evidence/<ticket>/` while you capture.
6. Upload every artifact into the pull request body with `gh pr edit --attach`. The repository holds no evidence file.
7. Publish motion as an animated GIF. A body gives no player. The renderer strips a `<video>` tag, and an mp4 inside an image tag shows a broken image. A GIF plays inline and loops.
8. Add an `## Evidence` block to the body. Name the artifact, the screen, and the proof it gives. The block holds no local path and no untracked file name.

Steps for backend and app logic:

1. Start the sandbox on the lane branch: `pnpm sandbox:up`. Read the status output before you trust it.
2. Seed a participant through the sandbox tools. Use the onboarding fixture, not a hand-made row.
3. Run the changed path. Call the query, send the mutation, or open the screen that reads it.
4. Capture the request, the response, and the stored document. Save the log or the screenshot under `/tmp/agent-tmp/<project>/evidence/<ticket>/`.
5. Add a `## Verification` block to the body. State the command or tap path, the observed result, the sandbox id, and one exit code per gate.
6. Stop the sandbox and say so in the report.

Rules:

- The proof shows the real app on a real simulator, against the real sandbox. A mock or a web build is a defect.
- Replace every network identifier with a placeholder such as `sandbox-host` or `simulator-1`.
- A clip keeps the dish, the value, or the state on screen long enough to read.
- A pull request without proof waits at the gate. Name the missing artifact.
- A green unit test does not replace the sandbox run. Say which claim the run settles.
- Release the lease and stop the sandbox after the capture.
- A reviewer reads the proof in the pull request, with no clone. An inline image renders with the body. A release link is banned: the reviewer leaves the review to see it.
- Each changed screen gets its own artifact. One screenshot of a screen that did not change proves nothing.
- An evidence file stays out of the repository. One route publishes it: `gh pr edit <pr> --attach <file>`. Never a release asset, a committed file, a raw URL, or an outside image host.
- Never write a local path, `/tmp` path, or untracked file name in the PR body or report. Write only the minted `github.com/user-attachments` URL. Put every image URL inside the table cells, never in a prose list.
- Keep each uploaded image small. Shrink a clip with `ffmpeg` before the upload, and keep the value or the dish name readable.
- A GIF stays under 10 MB at about 420 pixels wide. Confirm the frame count, and confirm one frame shows the action. A frame the eye cannot read is no proof.
- A person can reach one route that code cannot: the web editor turns a dropped clip into an inline player. `gh pr edit --attach` uploads images and video only, through its own path. A GIF stays the default because it needs no click. Ask the user when a true player is needed.
- One route, no exception: `gh pr edit <pr> --attach <file>`. A release asset, a committed file, a raw URL and an outside host are all defects.
- A follow-up that changes a proven surface recaptures that artifact. Remove the stale image, attach the new one, and name the new head sha. A block that names an older head fails the gate.
- An unchanged surface keeps its artifact. Do not recapture a screen that the follow-up did not touch.
- The GIF is the default. It needs no session, no account, and no click. Offer the player route once, then ship the GIF.
- When the app must run, build it on the mini and read `reference/macos-remote-build.md` first.
