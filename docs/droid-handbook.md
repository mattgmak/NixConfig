# Droid handbook

Nix-on-Droid on the physical phone. Rebuild from a fresh app install, plus every pitfall hit so far. Emulator notes at the end.

## Current device

| Fact | Value |
| --- | --- |
| Phone | Nothing Phone 3, aarch64 |
| adb | `100.123.82.99:<port>` over tailnet. The port changes on every reconnect. Check `adb devices`. |
| Build host | ramsay, `100.76.193.66` (Tailscale) |
| nix-serve | `http://100.76.193.66:5000`. Port 8181 on ramsay is a different service, 127.0.0.1 only. |
| App uid | `10468` today. Changes on reinstall. Query `id` inside the app shell. |
| Live gen | `/nix/store/d6scqxg17g2gs1871a12rakag389g6qg-nix-on-droid-generation` |
| nix-on-droid-path | `/nix/store/dbnxcdydxzv12cdbf5s5hrpbhsgrhh36-nix-on-droid-path` |

The phone resolves no hostname in proot. No `/etc/resolv.conf`, so `ramsay.dab-octatonic.ts.net` fails. Always pass the tailnet IP.

## Architecture

- Host config: `dendritic/hosts/Droid.nix` — flake output `nixOnDroidConfigurations.default` (aarch64, `mv.unstable` pkgs).
- Toolchain pins: nix-on-droid **master** (@ `df611d53`, 2026-08-21), nixpkgs-droid `24.05`. Do not bump nixpkgs-droid without testing — eval breaks against newer droid modules.
- Phone Nix is **2.34.8**. The bootstrap 2.18.8 cannot evaluate our flake (`inputs.self.submodules` and path-valued `url = ./vendor/...` both need Nix ≥2.19). So the host builds the first gen. After that the phone switches natively.
- Upstream #545: `activationPackage` eval needs `--impure` (hardcoded proot-static store paths).
- **Proot TCGETS2 fix** (upstream #529, `dff2d1e`): glibc ≥2.42 tcgetattr uses TCGETS2; Android SELinux denies it and old proot does not rewrite → `getting pseudoterminal attributes: Permission denied` kills every on-device build. Patched proot rewrites TCGETS2→TCGETS. aarch64 `dvf2ck9b…` (sha `713eb72b…`, 1054208 B), x86_64 `w7fksni0…` (sha `47243d24…`, 1080712 B).
- **Ordering trap**: activation runs `installPackages` before `installProotStatic`. With broken proot the first on-device switch dies at installPackages. Seed the patched proot by hand once: realise the gen, `install -m755 <patched-proot>/bin/proot-static $PREFIX/bin/proot-static`, close all app windows, reopen.
- **vtmux**: the vtmux overlay (Rust tmux 3.8 via zig) is the one drv that dominates the droid build under qemu — 30+ min on 1 of 32 cores. `dendritic/overlays/vtmux-overlay.nix` returns `{}` on `aarch64-linux`, so droid keeps real tmux 3.7b and the build drops to ~1 min. Do not remove that guard.
- **Flake-eval chicken/egg**: from a bare bootstrap, `nix-on-droid switch --flake .` fails at eval. Realise the master gen first, then switch with the gen's Nix on PATH:
  ```bash
  env PATH="$GEN/nix-on-droid-path/bin:$PATH" nix-on-droid switch --flake .#default \
    --option substituters http://100.76.193.66:5000 \
    --option trusted-substituters http://100.76.193.66:5000 \
    --option require-sigs false
  ```

## Fresh-install bootstrap

Host side:

```bash
# 1. Serve the host store. ramsay already runs nix-serve-ng on 0.0.0.0:5000.
tmux new-session -d -s nixserve "nix-serve -p 5000"

# 2. Build the phone gen (--impure required, upstream #545).
cd ~/NixConfig
nix build --impure --no-link --print-out-paths \
  --expr '(builtins.getFlake "git+file:///home/agent/NixConfig").nixOnDroidConfigurations.default.activationPackage'
# → $GEN. nix eval --print-out-paths alone does NOT build it, and nix-serve then 404s.
# Sanity: nix-store -qR $GEN | grep proot → dvf2ck9b… (patched).
```

Phone side:

1. Install the Nix-on-Droid app (F-Droid). First run downloads a bootstrap zip. Stock APK defaults to `bootstrap-release-23.11`, which 404s for aarch64-less channels. Set the URL to `https://nix-on-droid.unboiled.info/bootstrap-release-24.05`. Answer **N** to flakes.
2. The stock bootstrap lands on bare bash. Realise the gen, then activate (step 3). After that the phone switches natively.

```bash
# In the phone shell (proot).
export TMPDIR=/tmp   # app sessions leak TMPDIR=/data/local/tmp (unwritable)
GEN=/nix/store/<hash>-nix-on-droid-generation

# 3. Pull the closure. Flags beat nix.conf: the phone has no nix.conf at all,
#    and NIX_CONFIG values with spaces fail to parse.
nix-store --option substituters http://100.76.193.66:5000 \
  --option trusted-public-keys "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= ramsay.dab-octatonic.ts.net:PDwAu1/TAp46ziQMg3Wrhh+c2wa58OQzW+T/XG9dY9M=" \
  --realise --repair "$GEN"

# 4. Device age identity, then record the pubkey.
mkdir -p ~/.ssh && chmod 700 ~/.ssh
ssh-keygen -t ed25519 -N '' -f ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub
# → `Droid` in dendritic/ssh-keys.nix AND the let block of secrets/secrets.nix,
#   then rekey (see Secrets) BEFORE activating.

# 5. Activation. Extract paths from the gen's activate script and copy verbatim:
grep -oE '/nix/store/[^ ]*-home-manager-generation/activate' "$GEN/activate"
grep -oE '/nix/store/[^ ]*-setup-etc.sh' "$GEN/activate"
export TMPDIR=/tmp HOME_MANAGER_BACKUP_EXT=hm-backup
bash <hm-activate>
TMPDIR=/tmp bash <setup-etc.sh> /etc <gen-etc-path> .bak
```

proot `/bin` is toybox only: no bash, dirname, mkdir, readlink. Call store bash by absolute path, e.g. `/nix/store/8m76s9lqyh1if0vi3vrg6rwc2jl9lbrk-bash-5.3p15/bin/bash`.

`/etc/passwd` needs an entry for the app uid. Set `user.uid` and `user.gid` in `Droid.nix` to the app uid. The module default reads `id -u` on the build host (1000), so ssh aborts pre-auth with `No user exists for uid <uid>`.

```bash
# 6. Repoint the profiles. Two forms, pick by what runs next.
#    Manual trio: point straight at nix-on-droid-path.
ln -sfn "$GEN/nix-on-droid-path" ~/.nix-profile
#    nix-on-droid switch: it needs a symlink to the GEN dir, and errors
#    'is not a symlink' otherwise.
rm -f ~/.nix-profile
env PATH="$GEN/nix-on-droid-path/bin:$PATH" nix-on-droid switch --flake .#default
#    Never `nix-env --set` here: it points at the gen dir, which has no
#    etc/profile.d, and login-inner aborts at line 13.

# 7. Root the nix-on-droid-path against GC (pitfall 20).
ln -sfn "$GEN/nix-on-droid-path" /nix/var/nix/gcroots/nix-on-droid

# 8. Force-stop the app, reopen. Starship prompt should render in ~3 s.
adb shell am force-stop com.termux.nix
adb shell am start -n com.termux.nix/com.termux.app.TermuxActivity
```

Post-boot verification:

```bash
echo $-                 # must contain i
echo ${#PROMPT}         # 273
ls -la ~/.termux/font.ttf            # REAL FILE (not a store symlink)
sha256sum /data/data/com.termux.nix/files/usr/bin/proot-static   # 713eb72b…
nix --version            # 2.34.8 on master-gen
tmux -V                  # 3.7b, not vtmux
cowsay droid-ok          # package set live
ssh ramsay hostname      # Ramsay, rc 0
time zsh -i -c exit      # ~3 s, not ~25 s
```

## Redeploying a generation (no reset)

Build on the host → realise on the phone → activate → repoint → re-root the gcroot → force-stop and reopen.

The reliable phone-side loop is the login patch: `content write` a patched `files/usr/bin/login` whose final `exec` runs an inline `sh -c` deploy script, then force-stop and restart `TermuxActivity`. Restore `login` byte-identical when done.

`switch_rc=0` proves nothing. `installPackages` can fail while switch still exits 0. Verify side effects: the binary must exist and run.

Adding a package changes nix-on-droid-path. `user.uid` changes do not. Re-root the gcroot after any package-set change.

## SSH from phone to hosts

- `~/.ssh/config` must include a `goofeus` block → `User agent` (goofy does not exist; valid users `agent`, `root`), `HostName 100.111.11.128`, `IdentityFile ~/.ssh/id_ed25519`.
- Dangling symlink into a garbage-collected store path → write a real file, `chmod 600`. Durable fix = `programs.ssh.matchBlocks.goofeus` in `Droid.nix`.
- Seed `known_hosts`: `ssh-keyscan -H <host-or-ip> > ~/.ssh/known_hosts`.
- Missing `/etc/resolv.conf` breaks in-proot DNS. Pin IPs in config until `/etc` is repaired.
- `Droid.nix` also defines `programs.zsh.shellAliases.ramsay`: `ssh -4 -p 22 -o PreferredAuthentications=publickey agent@100.76.193.66`, mosh fallback when present. No `-i`, so it uses `~/.ssh/id_ed25519`.
- Verify: `ssh goofeus echo ok` → `ok`, rc 0.

## Secrets (agenix)

- Recipient for the phone is the `Droid` var, defined twice: `dendritic/ssh-keys.nix` and the `let` block of `secrets/secrets.nix`. Keep them identical.
- 10 pi API secrets (opencode, openrouter, mercury, context7, github-mcp, immich, cline, deepseek, commandcode, hf) list `Droid` as a recipient.
- Rotating `ssh-keys.nix` without rekeying breaks `agenixMount` with `age: error: no identity matched any of the recipients`.
- Rekey with agenix: `cd secrets && RULES=./secrets.nix agenix -r -i ~/.ssh/id_ed25519`.
- Rekey without agenix (no agenix package on ramsay): decrypt with `age -d -i /run/agenix/agent-ramsay-age-key`, re-encrypt with `age -a` passing **one `-r` per recipient** — one recipient per flag, or you get `too many INPUT arguments`.
- `age.identityPaths` in `Droid.nix` must be an absolute path. The `${HOME}` form fails eval. Point it at `/data/data/com.termux.nix/files/home/.ssh/id_ed25519`.
- On-device decryption is the `agenixMount` activation step (`dendritic/home-modules/zsh/zsh.nix`): plain `age -d -i ~/.ssh/id_ed25519` per secret into `$HOME/.local/state/agenix/`.
- Root-only secrets (agent-age-key, cloudflare-caddy) are not encrypted to `Droid` and never reach the phone.
- The private key exists only in app data. App reset = new key = rekey.

## Pitfalls (all encountered, all real)

1. **Old proot PTY failure** — fixed by the master pin. `getting pseudoterminal attributes: Permission denied` at installPackages. Root cause glibc ≥2.42 TCGETS2 vs SELinux. See Architecture.
2. **`TMPDIR=/data/local/tmp` leak**: app and adb sessions export an unwritable TMPDIR. Prefix every nix/HM command with `env TMPDIR=/tmp`.
3. **`.zshenv` secret poll**: interactive shells wait 300×10 ms for the first secret file. Broken decryption means every shell start burns the full loop, ~25 s prompt. Symptom of agenix, not zsh.
4. **Non-interactive login shell**: `login-inner` execs zsh without `-i`, and isatty(0) fails under proot even on a real pts → `.zshrc` skipped, no prompt. Fixed by the `profileExtra` re-exec guard in `zsh.nix` (`exec zsh -l -i`, `_NOD_REEXEC` sentinel).
5. **agenix mount**: its HM module decrypts via a systemd user service under `XDG_RUNTIME_DIR`. Android has no systemd and leaves it empty. Fixed by `age.secretsDir = ${HOME}/.local/state/agenix` plus the `agenixMount` step.
6. **Stale Droid recipient**: a pubkey from an older install leaves every secret decrypt failing silently. Regenerate and rekey after every app reset.
7. **compinit abort**: root-owned store dirs in fpath fail compaudit under the app uid, so every shell prompts `[y/n]`. Fixed with `compinit -u` in `Droid.nix`.
8. **`shasum` missing**: compdump used `shasum` (perl), and droid has no perl. Now `md5sum` in `zsh.nix`.
9. **Terminal font / DRAWER / colors as real files**: HM `home.file` makes store symlinks, but the app process runs outside proot with no `/nix` mount, so `~/.termux/font.ttf`, `termux.properties` and `colors.properties` never resolve and the app falls back to built-in defaults. Fix: materialise real files in a `home.activation` copy step, running AFTER `writeBoundary` on every gen.
10. **proot-termux-static substitution**: upstream hardcodes aarch64 proot store paths (#545); only `https://nix-on-droid.cachix.org` carries them. Already in `Droid.nix` substituters. Removing it breaks aarch64 eval.
11. **Remote builders**: `ssh-ng` builders in `nix.extraOptions` break HM activation on Termux (same PTY error). Keep disabled.
12. **`setup-etc` order**: after HM activate. `ls /etc` must show a real directory (passwd, hosts, resolv.conf, static), not `lrw-r--r-- … /etc -> /system/etc`. Wrong body → `/etc/passwd` missing → ssh `No user exists for uid <uid>`, DNS dead.
13. **`/etc/passwd` app uid**: the module default reads `id -u` on the build host (1000). Set `user.uid` and `user.gid` in `Droid.nix` instead of appending a line.
14. **yazi cross-build flakiness**: aarch64 yazi (mlua-sys) ICEs under qemu-binfmt (`Illegal instruction` in gcc). Transient — retry.
15. **adb cannot touch app data**: no root, app not debuggable, so `run-as` fails. Host file access goes through the DocumentsProvider: `content://com.termux.nix.documents/document/<%2F-encoded abs path>`.
16. **`content write` cannot truncate or create**: it overwrites at offset 0 and leaves stale tail bytes, and a nonexistent path throws `FileNotFoundException`. A script ending in `exec` is safe, since sh never reads past it. Echo a `RUNn` marker into the log each run and read with `sed -n '/RUNn/,$p'` to cut stale content.
17. **`content read` collapses newlines to spaces** and appends `\r\n`. Round-tripping a file through it corrupts keys (this is what broke `id_ed25519`). Verify integrity against a local copy, not `md5sum` of adb output.
18. **`login-inner` is read-only** (`r--r--r--`): run as `sh <path>`, never exec. Restore the `login` wrapper byte-identical after patching (md5 `f0073d67fbc36cc278adf3c7c8653967`, 2036 B).
19. **No git/curl in the stock bootstrap**: the 24.05 bootstrap ships only nix-on-droid. Use `nix-shell -p git`, or the flake `environment.packages` after activation.
20. **post-deploy GC chop**: host GC prunes store paths the phone symlinks point at → dangling `~/.zshrc`, `~/.ssh/config`, `~/.termux/*`, dead `/etc/static/*`. A profile symlink is not a nix root, so root the path: `ln -sfn $GEN/nix-on-droid-path /nix/var/nix/gcroots/nix-on-droid`. This recurs on every deploy.
21. **`nix-store --realise` no-ops** on a path the DB marks valid but whose files are gone. Add `--repair` to force a re-download. nix-store 2.34.8 has no `--valid` flag.
22. **Phone substituter needs explicit flags**: no `/etc/nix/nix.conf` exists, so `substituters` is empty. `--store` makes the remote the store instead of a substituter, and `NIX_CONFIG` with spaces gives `Cannot parse Nix store trusted-public-keys`. Pass `--option substituters` and `--option trusted-public-keys` on the command line, including the ramsay key or the substitute is ignored as unsigned.
23. **Host build of the droid gen is slow** when vtmux is on: one drv under qemu-aarch64 uses ~1 of 32 cores. The vtmux guard fixes it. Building on ramsay never offloads to a remote builder; the `ssh-ng` builder only offloads on-device builds.
24. **RunCommandService needs a live shell and an unlocked screen**: `am start-foreground-service -n com.termux.nix/com.termux.nix.RunCommandService --es command '…'` returns `Error: Not found; no service started` while the keyguard holds `TermuxActivity`. It also runs as the adb uid, so it cannot write app home — write to `/data/local/tmp`. The `--es command=…` form avoids `Unknown option` on flags like `-V`.
25. **`adb input text` eats spaces**: escape with `\ `, or tap the Termux extra-key CTRL row (displayed 200,1667) and send `u` to clear the line.
26. **proot `/bin` is toybox only**: no bash, dirname, mkdir, readlink. Use absolute store paths.
27. **Phone screen unlock over adb can fail**: keyevent 224/82/26, swipe and `wm dismiss-keyguard` all left `mKeyguardUnlocked=false` with black screencaps. Ping the user to unlock by hand.

## Emulator (x86-avd)

- `nixOnDroidConfigurations.x86-avd` = x86_64 variant (`mv.unstable` x86_64 pkgs). Same flow, substituter `http://10.0.2.2:8181` from inside the AVD.
- API 36 images SIGSEGV the stock APK (SELinuxUtils crash). Use API 30 x86_64 `google_apis`. Launch with `-grpc <port> -grpc-use-token` for argent discovery.
- First bootstrap downloads ~112 MB and extracts ~44 min (I/O bound). Guest egress over slirp is glacial — always serve the host store instead of cache.nixos.org.
- Emulator window class is `Emulator` (XWayland Qt app, not qemu-*). Hyprland rules in `dendritic/home-modules/hyprland/lua/window-rules.nix`: `class = "(Emulator)"` → float+center+pin (all hosts), workspace 6 (Desky only).
- Emulator E2E (2026-10-17): master gen `yysshwyc…` realised from local nix-serve, patched proot swapped (sha `47243d24…`), plain `nix-on-droid switch --flake .#x86-avd` with Nix 2.34.8 → RC=0, zero PTY errors. Second rebuild also RC=0 (54 s).
- Manual bootstrap debugging on a wiped AVD: symlinks made by plain `adb shell` (shell uid) inside app-private dirs get EACCES for the app uid, and proot reports ENOENT (`bin/sh not found`). Recreate them as the app uid via `run-as com.termux.nix`.
- Hand-unpacked bootstrap needs app-uid ownership of `etc/` and `usr/lib` too, else upstream `setUpEtc` prompts interactively and wedges activation.
- The bootstrap installer refuses cleartext HTTP (`Cleartext HTTP traffic to 10.0.2.2 not permitted`). Host HTTP bootstrap URLs do not work in-app; unpack manually.

## Quick reference

| Task | Command |
|---|---|
| Build gen (host) | `nix build --impure --no-link --print-out-paths --expr '(builtins.getFlake "git+file:///home/agent/NixConfig").nixOnDroidConfigurations.default.activationPackage'` |
| Verify patched proot in gen | `nix-store -qR $GEN \| grep proot` → `dvf2ck9b…` |
| Serve store (ramsay) | `nix-serve -p 5000` |
| Pull gen (phone) | `nix-store --option substituters http://100.76.193.66:5000 --option trusted-public-keys "<cache> <ramsay>" --realise --repair $GEN` |
| Root against GC (phone) | `ln -sfn $GEN/nix-on-droid-path /nix/var/nix/gcroots/nix-on-droid` |
| On-device switch | `rm -f ~/.nix-profile; env PATH="$GEN/nix-on-droid-path/bin:$PATH" nix-on-droid switch --flake .#default` |
| Verify ssh (phone) | `ssh ramsay hostname` |
| Rekey secrets (host) | `cd secrets && RULES=./secrets.nix agenix -r -i ~/.ssh/id_ed25519` |
| Rollback (phone) | `nix-on-droid rollback` |