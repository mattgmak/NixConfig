# Replace tmux with vtmux

Goal: run vtmux in place of tmux on every host. Keep the current config, plugins and scripts.
Status: implemented on branch vtmux-drop-in (not merged).

Checked against `github:martintrojer/vtmux` rev `56838319224e7fce5e50294aaca4e6d6e6f4672b`
(`vtmux` 3.8.0-rc.3) on 2026-02-18.

## Why

`dendritic/overlays/tmux-master-overlay.nix` pins tmux master rev `2677466` for popup and floating
redraw flicker fixes (#5336, #5398, #5350). vtmux reimplements tmux 3.8 in Rust on
`libghostty-vt`, and it claims byte-for-byte CLI, config, format, hook and control-mode parity.

Three gains:

1. Live upgrade. `tmux vtmux-upgrade -b <path>` swaps the binary under a running server. This keeps
   the Ramsay `agents` session and every peer pane through a switch.
2. Scrollback memory. One million lines settle at 103 MB, against 622 MB for tmux.
3. Pane output CPU. It costs 0.43 to 0.54 times tmux's cost.

## What already holds

This study reads vtmux source, its option table and its `compat/DIVERGENCES.md`.

| Surface in this repo | Verdict |
|---|---|
| `programs.tmux` options in `dendritic/home-modules/tmux.nix` | present in the 3.8 option table, `allow-passthrough` and `extended-keys-format` included |
| Plugins: sensible, yank, resurrect, continuum, powerkit, floax, tmux-fzf, fzf-tmux-url, fuzzback, better-mouse-mode, tmux-jump | shell plus tmux CLI only, so unaffected |
| `display-popup -E -b -T -s -w -h` in `agent-sesh-profile-picker` | `-s` style, `-b` border lines and `-T` title all handled |
| `tmux server-access` in `spawn-approval-session` | command present |
| `tmux -S /run/user/$(id -u)/tmux-$(id -u)/default` | the `tmux` symlink name makes it use tmux's sockets |
| `capture-pane -p -S -$hist` in `parallel-work` verifier | `-e` variants are the only divergent ones, and this call omits `-e` |
| `tmux-jump` and `tmux-powerkit` Python patches | they patch plugin shell, not tmux C source |

The two patch scripts stay valid. They match shell text in the plugin, so a different tmux binary
does not move the anchors.

## Change

1. Add the flake input:
   ```nix
   vtmux = {
     url = "github:martintrojer/vtmux";
     inputs.nixpkgs.follows = "nixpkgs";
   };
   ```
   `follows` avoids a second nixpkgs copy. The repo's pin carries `zig_0_17` 0.17.0, which the build
   needs.
2. Add `dendritic/overlays/vtmux-overlay.nix`. Replace `tmux` for the whole eval:
   ```nix
   flake.vtmuxOverlay = final: _: {
     tmux = inputs.vtmux.packages.${final.stdenv.hostPlatform.system}.vtmux-as-tmux;
   };
   ```
   `vtmux-as-tmux` is `symlinkJoin` with `bin/tmux -> bin/vtmux`. `argv[0]` is `tmux`, so
   `tmux -V` prints `tmux 3.8` and the socket paths stay tmux's.
3. Swap the overlay in `dendritic/overlays.nix`. Remove `tmuxMasterOverlay` and add
   `vtmuxOverlay` to `common-overlays`. One overlay covers `programs.tmux.package`, the
   `pkgs.tmux` uses in `Ramsay.nix` and `Goofeus.nix`, and `spawn-approval-session`.
4. Delete `dendritic/overlays/tmux-master-overlay.nix`. A `src` override does nothing to a binary
   package.
5. Keep `programs.tmux` as it is. `programs.tmux.package` reads `pkgs.tmux`, so the overlay alone
   is enough. Set it by hand only if the overlay form fails.

## Risks

- **Redraw flicker.** The master pin exists for three popup and floating fixes. vtmux fixes
  several related bugs (D-047, D-050, D-053), but no entry names those three. Test popup open and
  close, `bind r` reload, and a floax popup over heavy output.
- **Build cost.** No cache.nixos.org hit. `nix build --dry-run` builds Rust, `zig` and
  `libghostty-vt` from source, once per system. MacMini builds `aarch64-darwin` on the Mac itself.
  `scripts/host-sandbox.sh macmini` cannot cover that from Linux.
- **Release state.** 3.8.0-rc.3 is a release candidate. Rollback is the two overlay files and one
  flake input.
- **Divergence in scrolling history.** `#{history_bytes}` is an estimate (D-001). `capture-pane -e`
  lays out lines differently (D-027). No script here reads either.
- **Version string.** `#{version}` stays `3.8` and `vtmux -V` differs from `tmux -V`. No check in
  this repo reads the version.

## Verification

1. `bash scripts/host-sandbox.sh ramsay --tier eval`.
2. `bash scripts/host-sandbox.sh ramsay`. Then read the tier table before a switch.
3. On Ramsay: `tmux -V`, then attach to `agents`. Check the status bar, session pill and hostname
   pill. Open an `agent-sesh` popup, press `t` for floax, press `a` for the picker. Press
   `bind r` and watch for flicker.
4. Run one `parallel-work` fan-out. The verifier reads `list-panes`, `list-windows` and
   `capture-pane`.
5. Run `scripts/approve-and-deploy.sh --dry-run` against a scratch branch. It needs the socket
   path and `list-panes -s -F`.
6. Test one live upgrade: `tmux vtmux-upgrade -b "$(nix build --no-link --print-out-paths .#...)"`.
   Panes and scrollback must survive.

## Rollback

Restore `tmux-master-overlay.nix`, drop the `vtmux` input, and switch. Saved `resurrect` state moves
both ways.

## Implementation notes

2026-12-11:

- Ordering deviation: the wrapper-modules card (nix-wrapper-modules-hybrid.md) is still
  planned/not-started, so this branch sits on main ea05dfa instead of waiting. Both touch
  flake.nix inputs — rebase if wrapper-modules lands first.
- vtmux input pinned to rev `5683831` (the checked rev above), not the default branch.
- `inputs` reaches the overlay module: flake-parts `mkFlake { inherit inputs; }` passes
  `inputs` to every import-tree module, so the module signature is `{ inputs, ... }`,
  not `{ ... }`. Same shape as `dendritic/mv.nix`.

### Verification results (2026-12-11)

- Lint: nixfmt clean on flake.nix and vtmux-overlay.nix; deadnix and statix clean.
  `dendritic/overlays.nix` fails nixfmt on BOTH branches (pre-existing on main; a
  whole-file reformat would drag ~70 unrelated lines, left alone).
- host-sandbox ramsay: eval AND build both fail with `terminfo.nix: attribute
  'terminfo' missing` — reproduces identically on main (pre-existing at the current
  nixpkgs pin, unrelated to vtmux).
- Smoke test (vtmux-as-tmux 3.8.0-rc.3 built from
  `github:martintrojer/vtmux/5683831#vtmux-as-tmux`):
  - `tmux -V` prints `tmux 3.8` (argv[0] trick works).
  - Server starts on the repo's full `~/.config/tmux/tmux.conf`: all 11 plugin
    run-shells load (sensible, yank, resurrect, continuum, powerkit, floax, tmux-fzf,
    fzf-tmux-url, fuzzback, better-mouse-mode, tmux-jump); `@powerkit_*`,
    `@resurrect-*`, `@fzf-url-open` options all set.
  - `list-panes` and `capture-pane -p -S -` (deep history) work.
  - Sockets: default lands at `/tmp/tmux-<uid>/default`; the explicit
    `-S /run/user/<uid>/tmux-<uid>/<name>` form works too — path scheme unchanged.
  - Live upgrade: `vtmux -S <socket> vtmux-upgrade -b <vtmux-bin>` exits 0; running
    session and scrollback survive. `-b` wants the vtmux binary FILE, not a bin dir,
    and the `vtmux` argv[0] probes `/tmp/vtmux-<uid>/default`, so pass `-S`
    explicitly when upgrading a tmux-named server.
