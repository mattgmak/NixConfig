---
name: nixconfig-worktree
description: >
  Use for every NixConfig edit. Choose direct or worktree flow, keep Pi Roam
  plugin work separate, run required checks, and leave deployment to the owner.
version: 1.0.0
source: "Hermes nixconfig-worktree 1.4.0"
license: MIT
---

# nixconfig-worktree (Pi Roam workflow)

Use this skill before any edit under `/home/agent/NixConfig`. Read the root
`AGENTS.md` and the nearest nested `AGENTS.md`. Keep one task per branch and
one worktree per task.

## Choose the workflow

| Change | Workflow | Rules |
| --- | --- | --- |
| Small skill, docs, AGENTS.md, or Pi config JSON change with no deployment | `direct` | Confirm `main`. Edit in place. Do not use `wt`, push, or `nh`. |
| Package, module, service, activation, large change, or owner review | `worktree` | Create a branch and worktree. Never edit `main` for the task. |

If the choice is unclear, ask the owner. Default to `worktree` for deployment.

## Pi Roam and NixConfig boundaries

- Use Pi Roam for plugin source, worker hooks, web UI, sessions, and MCP server configuration.
- Use NixConfig for external executables and machine dependencies.
- Do not use `pi-local`, Hermes, or the old Pi TUI for Pi Roam implementation.
- If this Pi is not managed by NixConfig, use the equivalent deployment path for external binaries. Do not force a Nix migration.

## Direct workflow

1. Confirm the branch with `git branch --show-current`. It must print `main`.
2. Edit only the allowed file in place.
3. Run `git add -N <file>` for a new file when a flake evaluation needs it.
4. Commit only when the user or the applicable instructions request a commit. Use the subject-only convention.
5. Do not push. Do not run `nh` or a switch.
6. Report the changed path and Git status.

## Worktree workflow

1. From `/home/agent/NixConfig`, run `wt switch --create <branch>`.
2. Read the path with `wt list --format json` and `jq`. Use absolute paths and `git -C <worktree>`.
3. Read the applicable instructions again in the worktree.
4. Materialize submodules only when the change needs a checkout. For a nix-only change, skip the update and use `--flake "git+file:///home/agent/NixConfig?ref=refs/heads/<branch>"`.
5. Edit only the worktree. Run `git add -N <file>` for new files before evaluation.
6. Lint every changed `.nix` file, excluding `vendor/`:

   ```sh
   nix run nixpkgs#nixfmt -- --check <file>
   nix run nixpkgs#deadnix -- <file>
   nix run nixpkgs#statix check <file>
   ```

   Compare findings with `main` before fixing them.
7. Commit only when authorized. Use one subject line, imperative mood, capitalized first word, and a final period.
8. Verify with `bash scripts/host-sandbox.sh <host> --tier eval`, then `--tier build`. Use `--tier vm` for services, units, or activation changes.
9. Show the owner `git -C <worktree> diff main` and `git -C <worktree> log main..<branch> --oneline` in Pi Roam. Do not run the deploy script.

## Owner gate

- The owner reviews the diff and approves in Pi Roam or the existing approval pane.
- Do not run `approve-and-deploy.sh`, `wt merge`, `git push`, `nh`, or a switch without an explicit same-session owner request.
- If the owner uses the existing script, prefill its command in a terminal and leave it unentered. Pass the required hosts and caller.
- The owner runs the switch or rebuild. Verify the rendered artifact after deployment.
- Use Pi Roam context and handoff tools for continuity. Do not write `HANDOFF.md` unless the owner requests it.

## Never

- Edit `main` for a worktree task or edit another task's worktree.
- Use raw `git worktree`. Use `wt`.
- Edit a vendored repo in the parent checkout. Use its own submodule worktree when required.
- Run `pi-local` or Hermes for Pi Roam work.
- Use `grep`. Use `rg`.
- Prefix commands with `cd <cwd> &&`. Use absolute paths or `git -C`.
- Prefix commands with `sleep`. Use a blocking wait or a background task.
- Deploy, merge, push, or clean up an unapproved worktree.
