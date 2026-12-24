# Vendoring convention

Third-party repos = git submodules. All under root `vendor/` — nothing else.
Two exceptions: `pi-away`/`pi-model-pick` (Pringled/pi-extensions) and
`rpiv-todo`/`rpiv-ask-user-question` plus their `rpiv-i18n`, `rpiv-config` and
`rpiv-mono` manifest dirs are direct copies under
`dendritic/home-modules/pi-coding-agent/extensions/`, not submodules. Each dir
README names its upstream repo.

## Skill authoring

Skills in `dendritic/skills/` (and any agent-written skill docs) are **caveman coded**: terse prose, no filler/hedging/articles. Keep all technical substance exact — commands, paths, code blocks, tables, frontmatter verbatim. Multi-step sequences stay unambiguous: don't compress away required order, warnings, or critical nuance.

```
vendor/<Owner>/<repo>/
```

- `<Owner>` — GitHub owner dir, URL casing (`mattgmak`, `MattDevy`, `Gentleman-Programming`)
- `<repo>` — bare repo name (`lean-ctx`, `pi-extensions`, `zen-wireframe-2`)

Rules:

- **No vendor dirs outside `vendor/`** — extensions, themes, skills, zen, tools all share it. Never `vendor/` under `dendritic/...`.
- **`.gitmodules` name = `owner/repo`** from git URL, not checkout path (`[submodule "mattgmak/lean-ctx"]`).
- **Pi extensions**: thin loader dir `dendritic/home-modules/pi-coding-agent/extensions/<name>/` — `package.json` (`pi.extensions: ["./index.ts"]`, optional `pi.skills`) + `index.ts` re-export `../vendor/<Owner>/<repo>/…`. Pi resolves loader imports against live `~/.pi/agent/extensions/<name>/` — depth fixed at 1 up, lands on `extensions/vendor` compat symlink → repo root `vendor/`. Submodule never inside `extensions/`.
- **Themes**: symlink `…/themes/<name>.json` → `../../../../vendor/<Owner>/<repo>/…`.
- **Skills**: symlink `dendritic/skills/<name>` → `../../vendor/<owner>/<repo>/…`.
- **Hermes skills**: plain file `dendritic/nixos-modules/hermes-skills/<name>/SKILL.md`, registered in `hermes.nix` `hermesHomeFiles`. Never a symlink, never under `dendritic/skills/`.
- `pi-ext-deps-install` installs vendor extension deps; skips non-extension repos (themes/skills/zen/tools) + special-cases `lean-ctx`, `pi-packages`, `fgladisch/pi-extensions`, `engram` (`npm ci --ignore-scripts` + `build.mjs` → `dist/`).
- **System switch/rebuild**: always defer to user to manually do switch/rebuild via `nh` for the current machine.
- **Change stays invisible until you bump the pin**: an eval reads a source through its pinned reference — a submodule pointer, a `flake.lock` input, a `url = "git+file:..."` entry. Fix every layer in order: commit and push the source repo, then `nix flake update <input>`, then commit `flake.lock`. Symptom: the new option or attribute "does not exist" while the file on disk shows the change.

New vendored repo: `git submodule add <url> vendor/<owner>/<repo>`, rename `.gitmodules` name → `owner/repo` if git used path. Full workflow + fork handling: `dendritic/skills/pi-setup/REFERENCE.md`.

## New packages

A package file lives in `dendritic/packages/` and uses the flake-parts module shape.
`import-tree` auto-imports the file as a module under `dendritic/`.
The file takes `{ ... }:` and defines `perSystem = { pkgs, ... }: { ... }`.
It registers the derivation under `perSystem` as `packages.<name>`.

Call `pkgs.callPackage` inline and keep the derivation logic in that one file.
Hosts reach the package through an overlay in `dendritic/overlays.nix` or through the consuming module, and the overlay joins the `common-overlays` list.
A temporary pin carries a TODO that names the version which lets it return to nixpkgs.

## Small-radius package bumps

Bump one package without moving the global nixpkgs input. Use a multiverse pin in `dendritic/mv.nix`.

1. Pick a revision that carries the version. Run `nix flake update multiverse` when the pinned index predates it, and commit `flake.lock` in the same commit.
2. Add an entry: `name = mv.at "<date-or-rev>";` or `name = mv.daysBehind <anchor> <n>;`.
3. Add an overlay in `dendritic/overlays.nix`: `pkg = self.legacyPackages.${system}.mv.<entry>.<pkg>;`. Add it to `common-overlays`.

Prefer a pin over `prev.<pkg>.overrideAttrs` when the newer version needs a newer toolchain, because the pin ships the matching toolchain. Keep `overrideAttrs` for version-only bumps with no toolchain change (e.g. `btopOverlay`).

## Flake sources

`nix store gc` deletes the flake input source trees. Nothing roots them by default,
because a source tree is neither a derivation nor an output. The
`home.activation.rootFlakeSources` entry in `dendritic/hosts/MacMini.nix` roots the
trees of the current lock. It calls `scripts/root-flake-sources.sh`, which makes
out-links under `$HOME/.local/state/flake-sources`. The nix daemon registers them
as root, so this needs no privilege. A big nixpkgs source tree costs about 5 GB.

## Flake evals

`builtins.getFlake "/Users/mattgmak/NixConfig"` reads the repo as a path flake. It copies the whole working tree, about 5 GB with submodules and node_modules. Every edit makes a new copy.

`nix flake metadata .` and `nix eval .#...` use git mode. That copy is 254 MB, and Nix shares it across evaluations.

Use the git form. An expression that needs `getFlake` names `git+file:///Users/mattgmak/NixConfig`.

A git-mode flake sees tracked files only. An untracked file stays invisible, so its module never loads. Run `git add -N <path>` after you create a file, before any eval or switch. This fault reached a switch on 2026-10-22 and failed it with `error: attribute 'uvBin' missing`.

Four path-flake evals cost 21 GB of store space on 2026-10-22.

## Repo locations

Each host has its own checkout, and the table names it. The Ramsay checkout is `/home/agent/NixConfig`, and the other Ramsay paths reach it without a second copy.

| Path | Form | Owner |
| --- | --- | --- |
| Ramsay `/home/agent/NixConfig` | the checkout | `agent:users`, group-writable, setgid, `core.sharedRepository = group` |
| Ramsay `/root/NixConfig` | symlink | tmpfiles |
| Ramsay `/var/lib/hermes` | symlink to the hermes state dir | tmpfiles |
| Goofeus `/root/NixConfig` | symlink to the built source store path | `scripts/deploy-goofeus.sh` |
| MacMini `/Users/mattgmak/NixConfig` | own checkout | macOS, separate |

`NH_OS_FLAKE=/root/NixConfig` now resolves to the agent checkout, so `nh` as root and `nh` as agent build the same tree.

1. One working directory holds one branch. Two people or two agents need two worktrees. One index serves the whole checkout, so `git add -N` by one user changes what another user builds.
2. The old root and hermes directories must go before the switch: `systemd.tmpfiles` cannot replace a directory with a symlink.
3. The main hermes agent runs as `agent`, so it needs no group grant. Only `hermes-alt` keeps its own user. `programs.git.config.safe.directory = "*"` replaces the per-script `-c safe.directory=` flags.

## Workflow choice: worktree or direct

Two workflows exist. Pick one before you edit, and ask the user when the choice is unclear.

`<repo-root>` means the checkout you work in. `## Repo locations` lists the path for each host.

| Workflow | Use it for | Where you work | Push | Approval |
| --- | --- | --- | --- | --- |
| `worktree` | Large changes, and changes that need a deployment or a user review. | New branch created with `wt`. | On merge. | `scripts/approve-and-deploy.sh` |
| `direct` | Small chores with no deployment, such as agent instruction files, skills, docs, and pi config json. | `main` at `<repo-root>`. | Never | None |

Never use `direct` for a change that needs an `nh` switch or a host build.

A submodule edit is a `worktree` change in that submodule's own repo. Run `wt switch --create <branch>` inside `vendor/<owner>/<repo>/`, commit and push there, then commit the pointer in the parent. `direct` never applies: the submodule has its own remote to push.

## Worktree workflow

The user starts every pi session, either `pi` or `pi-local`. The agent never starts a session. A `worktree` change runs in a fresh worktree. Run `wt switch --create <branch>` from the repo root. Use worktrunk (`wt`) only, never raw `git worktree`. Do not edit the `main` checkout in place for a `worktree` change.

The agent manages worktrees only: create one per task, keep the branch clean, and remove it after the merge. `wt` names each worktree `<repo>.<branch>` beside the repo, so every worktree inherits the group of the checkout.

Shell integration is off on this host, so `wt switch` cannot change your working directory. Read the path, then `cd`:

```sh
wt switch --create fix-ramsay-agenix   # branch + worktree, based on the default branch
wt list --format json | jq -r 'if type == "object" then (.items // [])[] else .[] end | select(.branch=="fix-ramsay-agenix") | (.path // .worktree.path)'
# Keep pi on <repo-root>; use git -C <path> for worktree commands.
git -C <path> submodule update --init            # the flake fetches every submodule
```

A fresh worktree has empty submodule directories, so every nix eval of its path fails until they exist. `git submodule update --init` clones every submodule from its URL, because git does not reuse the main checkout's git dirs. One dead URL stops the whole update. The clones can also land on commits that differ from the index, so the worktree stays dirty. Then `wt merge` commits that dirt into main. For a nix-only change, skip the update and name the branch in `--flake` instead.

A worktree is a separate flake ref. Nix copies its tree once and reuses that copy for every eval in the branch. Sandbox logs stay per session. Two agents work at the same time without touching each other's tree. `main` moves only when the approval script merges, so the shared checkout never holds a half-finished commit.

`scripts/host-sandbox.sh` resolves the flake with `git rev-parse --show-toplevel`, so it verifies the worktree you are in. Pass `--flake <path>` to point at another checkout. On a worktree with empty submodules, pass `--flake "git+file://<repo-root>?ref=refs/heads/<branch>"`. That form reads the branch through the main repo and needs no submodule checkout.

### Pane layout

Both the approval workflow and the hermes review session use one layout. One window holds everything: the pi session on the left (on the repo root), and the right side split into two stacked panes. The top-right pane runs `l` (the zsh lazygit wrapper) in the worktree under an interactive zsh. The bottom-right pane holds the approval command, typed but not entered, also in the worktree.

Pass `-t "$pi_pane"` on the first split, and pass that same id to `--caller`. Without it, tmux picks the session's active window. pi moves that window whenever it spawns a new one, so the ambient target is rarely the pi pane. An ambient value can also name another session's pane, and then the layout and the handoff prompt both land there.

From the pi pane, build the layout with two splits. Check the id first. Set `wt_path` from `wt list`, never the repo root:

```sh
branch=<branch>
hosts=<hosts in the blast radius>
pi_pane=$TMUX_PANE
case "$(tmux display-message -p -t "$pi_pane" '#{pane_current_command}')" in pi*) ;; *) exit 1 ;; esac
wt_path=$(wt list --format json | jq -r "if type == \"object\" then (.items // [])[] else .[] end | select(.branch==\"$branch\") | (.path // .worktree.path)")
lg=$(tmux split-window -h -t "$pi_pane" -P -F '#{pane_id}')
ap=$(tmux split-window -v -P -F '#{pane_id}' -t "$lg")
tmux send-keys -t "$lg" "cd \"$wt_path\" && l"
tmux send-keys -t "$ap" "cd \"$wt_path\" && scripts/approve-and-deploy.sh $branch --hosts \"$hosts\" --caller $pi_pane"
```

Never add a second window, and never kill the pi pane. Hermes uses the same recipe from its own pi pane: split the pane, run lazygit on top, and prefill the approve command below. There is no separate hermes route.

The approval command runs `sudo`, so it prompts for the agent password. The owner types it. No agent can deploy without that input, because no agent knows the password. Present the worktree diff to the owner before step 8: run `git -C <worktree> diff main` and `git -C <worktree> log main..<branch> --oneline`, and post both in the reply or the handoff. The owner reads the diff, then approves.

### Change workflow

No PRs. `wt merge` squashes the branch and fast-forwards `main`, so `main` moves
only in step 10. The script passes `--no-remove`, so the worktree survives for a
bad-deploy rebase. Cleanup is sent to a pi session on the repo root; never remove
the worktree while it is pi's cwd.

| Step | Owner | Command |
| --- | --- | --- |
| 1. Create worktree | agent | `wt switch --create <branch>` |
| 2. Edit the config | agent | — |
| 3. Track new files | agent | `git add -N <file>` |
| 4. Lint | agent | `nix run nixpkgs#nixfmt -- --check <file>`, `nix run nixpkgs#deadnix -- <file>`, `nix run nixpkgs#statix -- check <file>` on every changed `.nix` file; fix findings before commit |
| 5. Commit | agent | `git commit -m "<subject>"` |
| 6. Verify | agent | `bash scripts/host-sandbox.sh <host> --tier build` |
| 7. Fix and repeat | agent | commit each fix, then rerun until exit 0 |
| 8. Present the diff, open the approval panes | agent | post the worktree diff and commit list, set `hosts`, then build the panes per [Pane layout](#pane-layout) and `send-keys` the command |
| 9. Approve | user | read the diff, press Enter in the pane, type the sudo password |
| 10. Merge and push | script | `wt -C <worktree> merge main --no-remove`, then `git push origin main` |
| 11. Deploy | script | the `deploy_action()` table in `scripts/approve-and-deploy.sh`: Ramsay runs the sudo gate wrappers (password prompt), Goofeus deploys over ssh, GoofyDesky and GoofyEnvy run `nh` through their own NOPASSWD rule, MacMini prints its switch command |
| 12. Verify, then clean up | agent | pi gets the prompt the script sends into its pane. Keep pi's cwd on the repo root. On a good deploy, run `HOME=/home/agent wt -C <repo-root> remove --foreground -f -D <branch>`, then `HOME=/home/agent git -C <repo-root> push origin --delete <branch>` by default; ignore only the already-gone remote-ref error. Never run `wt remove` while pi's cwd is the worktree: it deletes pi's cwd and breaks the shell tool. On a bad deploy, rebase the worktree onto main, fix, and repeat from step 6 |
| 13. Close | script | `tmux kill-pane` on its own pane |

`scripts/approve-and-deploy.sh <branch> --caller <pane-id>` runs steps 10-13. Pass every host in the change's blast radius to `--hosts`. The script deploys what the running machine can reach, and names the rest in its output and in the handoff. Pass `--no-deploy` to merge and push only. A failed step stops the run and keeps the pane open. The handoff text carries the cleanup and the rebase instruction, so the caller never needs to change its own cwd.

Test it with `--dry-run`.

## Direct workflow

Use `direct` for a small chore that needs no deployment and no review pass. Examples: `AGENTS.md`, `dendritic/skills/`, and pi config json under `dendritic/home-modules/pi-coding-agent/`.

1. Confirm the branch: `git branch --show-current` must print `main`.
2. Edit the file in place. Do not run `wt`.
3. Run `git add -N <file>` for a new file, because a git-mode flake hides untracked files.
4. Commit with the subject-only convention.
5. Stop. Do not push, and do not run `nh`. The user pushes later.

A `direct` commit stays local, so a later `worktree` branch starts from it and carries it to the remote at its own merge.

A home-manager file built with `mkOutOfStoreSymlink` is live on save, so pi reads it after `/reload`.

## Sandbox verification

Verify a host config before `nh` installs it. Never verify by switching the machine you are on.

```sh
bash scripts/host-sandbox.sh ramsay --tier eval   # eval errors and option warnings
bash scripts/host-sandbox.sh ramsay               # eval, then build the closure nh installs
bash scripts/host-sandbox.sh --all --tier eval    # every host in one pass
bash scripts/host-sandbox.sh macmini              # darwin from Linux: module check only
bash scripts/host-sandbox.sh ramsay --tier vm     # build the QEMU image; --vm-boot boots it
```

| Tier | What it checks | Cost |
| --- | --- | --- |
| `eval` | Nix eval errors, option warnings, undeclared option names | 38 s for the first host of a tree, then cached |
| `build` | Every compile error in the closure `nh os switch` installs | instant when cached, else the full build |
| `vm` | Activation and boot failures a build cannot see | image build, then a headless QEMU boot with `--vm-boot` |
| `checks` | `nix flake check` on `dendritic/checks.nix`: host toplevels, VM images, the Ramsay VM test | seconds when cached, else the full eval |

Rules:

1. After any `.nix` edit, run the `eval` tier for the host you changed. Run `git add -N <file>` on new files first, because a git-mode flake hides untracked files. Commit first, because the script evaluates the committed tree. Pass `--allow-dirty` to skip the check.
2. Run the `build` tier before you propose a switch.
3. Run the `vm` tier when the change touches services, units, or activation scripts.
4. Exit code 0 means every check passed. `--json` prints one object per check. Logs stay in `${TMPDIR:-/tmp}/agent-tmp/NixConfig/<host>.<tier>.log`.
5. The script never activates a config and never runs `nh`. The user runs the switch (System switch/rebuild).
6. An off-platform host gets a weaker check. `macmini` on Linux checks the module set only, because nix cannot build `aarch64-darwin` there.

## Commit convention

Single standard for every agent and every host. Copy this rule into each agent file that owns a commit step. Do not restate a variant.

- **Subject only** — one line, no body, no trailers (`Co-authored-by`, `Signed-off-by`, etc.) unless user explicitly requests one
- **No prefix** — no `dendritic:`, `ramsay:`, `fix(ramsay):`, or other scope/Conventional-Commit prefix. The diff names the scope.
- **Never** pass `git commit --trailer` or append attribution trailers for agents or tooling — not default, not "helpful"
- Use plain `git commit -m "$(cat <<'EOF' … EOF)"` — subject line only inside the heredoc
- Imperative mood, capitalize first word, end with a period (e.g. `Generate pi themes from Stylix palette.`)
- One sentence per commit. Split two actions into two commits.

## Comments

- Fewest possible. Non-obvious *why* only — never *what*, no commented-out code, section banners, or change notes.
