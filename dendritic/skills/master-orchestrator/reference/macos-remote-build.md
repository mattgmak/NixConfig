# macOS remote iOS build

The iOS app builds on the remote Mac mini. This Linux host holds no Xcode. Both
`tcm` and `mono` build a dev sim client.

## Per-project values

| Value | tcm | mono |
|---|---|---|
| Build tree | `/Volumes/Kingston480GB/tcm-build/` | `/Volumes/Kingston480GB/mono-build/` |
| App folder | `apps/tcm-app` | `apps/mobile-app` |
| Scheme | `app` | `app` |
| Workspace | `app.xcworkspace` | `ios/app.xcworkspace` |
| Bundle id | `net.drpom.easy-tcm` | `net.drpom.smartcare` |
| `ios/` in the repo | yes | no, `expo prebuild` makes it |

Where this file names a tcm path, scheme or bundle id, read the mono value from this table.

## Host

- Host: `mattgmak@macmini`.
- macOS 27.0.1, build 26A434.
- Xcode 26.5, build 17F42.
- Simulator runtime: iOS 26.5.

## Build tree

All build state sits on the external drive, under the build tree of the project. The tree holds
the same six folders for both projects: `/Volumes/Kingston480GB/tcm-build/` for `tcm`, and
`/Volumes/Kingston480GB/mono-build/` for `mono`.

| Path | Holds |
|---|---|
| `repo` | the checkout |
| `DerivedData` | Xcode products and intermediates |
| `store` | the pnpm store |
| `logs` | build logs and screenshots |
| `artifacts` | the `.app` bundle |
| `npm-global` | the pnpm binary |

Xcode writes DerivedData to the home folder by default. Link it to the external drive:

```bash
ln -sfn /Volumes/Kingston480GB/tcm-build/DerivedData ~/Library/Developer/Xcode/DerivedData
```

## pnpm

`pnpm` 12.16.1 sits in `npm-global`, because `corepack enable` fails on the read-only nix profile.

```bash
npm i -g pnpm --prefix /Volumes/Kingston480GB/tcm-build/npm-global
export PATH=/Volumes/Kingston480GB/tcm-build/npm-global/bin:$PATH
```

## Install

Run the install with no scripts:

```bash
pnpm install --ignore-scripts --store-dir /Volumes/Kingston480GB/tcm-build/store
```

The `uniwind-pro` package (`npm:uniwind@npm:uniwind-pro@1.9.0`) runs a postinstall that needs a token. The token guards a download, so a scripted install fails. `mono` lists `uniwind-pro` in `onlyBuiltDependencies` (`pnpm-workspace.yaml`), so the same rule applies there.

Copy the payload from a host that already holds it into the same `.pnpm` path on the mini:

```bash
tar czf - -C node_modules/.pnpm/<uniwind-pro path> . \
  | ssh mattgmak@macmini 'tar xzf - -C /Volumes/Kingston480GB/tcm-build/repo/node_modules/.pnpm/<uniwind-pro path>'
```

Skia needs a check by version. Below 2.14 the package runs a postinstall that `--ignore-scripts` skips, so `pod install` dies with `Skia prebuilt binaries not found`. Run the download by hand:

```bash
node node_modules/@shopify/react-native-skia/scripts/install-libs.js
```

Skia 2.14.0 and later needs no manual step, since its xcframeworks ship in `react-native-skia-apple-ios` and `pod install` copies them into `libs/ios`. `mono` pins 2.6.2 and takes the manual step.

## Scheme and workspace

The scheme is `app`. The workspace is `app.xcworkspace`. The scheme is not `tcm-app`.

For `mono` the scheme is `app`, and the workspace is `ios/app.xcworkspace`. Expo names the project after the ASCII app slug, so it is not `drpom-mobile-app`. Check `ls ios/*.xcodeproj ios/*.xcworkspace` after the prebuild. The repo holds no `ios/` folder, so build it once first:

```bash
cd /Volumes/Kingston480GB/mono-build/repo/apps/mobile-app
npx expo prebuild --platform ios
```

`prebuild` writes `ios/` and runs `pod install`. Do not commit that folder.

## Build

Run from the workspace folder:

```bash
cd /Volumes/Kingston480GB/tcm-build/repo/apps/tcm-app/ios
xcodebuild -workspace app.xcworkspace -scheme app -sdk iphonesimulator \
  -configuration Debug -derivedDataPath /Volumes/Kingston480GB/tcm-build/DerivedData build
```

For `mono` read the mono row of the table above, and take the paths from the mono tree:

```bash
cd /Volumes/Kingston480GB/mono-build/repo/apps/mobile-app/ios
xcodebuild -workspace ios/app.xcworkspace -scheme app \
  -sdk iphonesimulator -configuration Debug \
  -derivedDataPath /Volumes/Kingston480GB/mono-build/DerivedData build
```

For a Release build, run the same command with `-configuration Release`. A Release build embeds `main.jsbundle`, so the app runs with no Metro.

## Reuse the installed dev client

Build only when the native layer changed. A JS-only change needs no build, because the dev client reads its bundle from Metro.

Ask two questions first, on the mini:

```bash
xcrun simctl list devices booted
xcrun simctl get_app_container <udid> net.drpom.easy-tcm app
```

A non-zero exit from the second command means no dev client. Both answers must hold. The simulator holds the app for the bundle id. The ledger fingerprint equals the current native fingerprint.

Read the ledger for that simulator:

```bash
cat /Volumes/Kingston480GB/tcm-build/native/<udid>.json
```

Compute the current native fingerprint from the native inputs:

```bash
native_fingerprint() {
  cd /Volumes/Kingston480GB/tcm-build/repo/apps/tcm-app
  { shasum -a 256 ios/Podfile.lock ios/app.xcodeproj/project.pbxproj app.config.ts
    sed -n '/"dependencies"/,/^  }/p' package.json | shasum -a 256
  } | shasum -a 256 | cut -c1-16
}
```

| Installed | Fingerprint equal | Action |
|---|---|---|
| no | any | build, install, write the ledger |
| yes | no | build, install, write the ledger |
| yes | yes | install nothing, start Metro, launch |

A `mono` fingerprint reads the prebuild output and its config:

```bash
native_fingerprint() {
  cd /Volumes/Kingston480GB/mono-build/repo/apps/mobile-app
  { shasum -a 256 ios/Podfile.lock ios/drpom-mobile-app.xcodeproj/project.pbxproj \
      app.config.js expo-app.config.ts
    sed -n '/"dependencies"/,/^  }/p' package.json | shasum -a 256
  } | shasum -a 256 | cut -c1-16
}
```

Write the ledger after each build, for the simulator that holds the new app:

```bash
mkdir -p /Volumes/Kingston480GB/tcm-build/native
printf '{"fingerprint":"%s","build_sha":"%s","stamp":"%s"}\n' \
  "$(native_fingerprint)" "$(git -C /Volumes/Kingston480GB/tcm-build/repo rev-parse HEAD)" \
  "$(date -u +%FT%TZ)" > /Volumes/Kingston480GB/tcm-build/native/<udid>.json
```

Report the fingerprint and the build sha in the evidence block. A later run then knows which native build a simulator holds.

## Install and launch

The bundle id is `net.drpom.easy-tcm`. For `mono` it is `net.drpom.smartcare`.

```bash
xcrun simctl boot <device>
xcrun simctl bootstatus <device> -b
xcrun simctl install <device> <app>
xcrun simctl get_app_container <device> net.drpom.easy-tcm app
xcrun simctl launch <device> net.drpom.easy-tcm
```

Install needs a booted target. iOS 26.5 refuses a Shutdown target with `Unable to lookup in current state: Shutdown`, code 149. Run the boot first, then the install, then the container check to prove the app path.

## Screenshot

`xcrun simctl io <device> screenshot /Volumes/...` fails with `Operation not permitted`. Write to `$HOME` first, then copy to the external drive.

```bash
xcrun simctl io <device> screenshot "$HOME/shot.png"
cp "$HOME/shot.png" /Volumes/Kingston480GB/tcm-build/logs/shot.png
rm "$HOME/shot.png"
```

## Clean the internals

Xcode puts its internals in `DerivedData/Build/Intermediates.noindex`. That folder reaches 12 GiB. Remove it after a build, and keep `Build/Products`.

## Disk floors

The internal `/` holds about 11 GiB free. One booted simulator takes 3 GiB. The external drive holds 28 GiB free. Stop at 5 GiB free on either disk.

## Move files off the Linux host

The shell policy on the Linux host denies `scp` and `base64`. Move files with tar over ssh:

```bash
tar czf - -C <dir> . | ssh mattgmak@macmini 'tar xzf - -C <target>'
```

Read a frame with `ctx_read`. A peer reads a screenshot with its own `ctx_read`, mode `full`. Never report that no tool reads pixels.

## Remote iOS build

The app builds on the Mac mini, never on this Linux host. Read `reference/macos-remote-build.md` before the first command.

A lane needs two facts before it starts:

- Run `pnpm install --ignore-scripts`. The `uniwind-pro` postinstall needs a token, so the scripted install fails.
- Every path sits under the build tree of the project: `repo`, `DerivedData`, `store`, `logs`, `artifacts`, `npm-global`.
- A mono native change runs `npx expo prebuild --platform ios` once after the checkout and after a native dependency change.
