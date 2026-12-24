---
name: version-bump
description: "Invoke version-bump for every tracked GitHub release and every NixConfig version bump, not only Pi-Bolt; verify stable releases and consolidate pending updates."
---

# version-bump

## Consolidated workflow

1. Use branch `version-bump`, its worktree, and one `wt-version-bump` tmux session. Read the worktree path from `wt list --format json`; never guess it. Reuse the existing worktree, branch, and session on later runs. Never create a parallel bump branch/worktree/session or edit main, another worktree, or an unrelated tmux session.
2. If no worktree exists, create it through the established `wt switch --create version-bump` flow. Use the established work-session flow for the single tmux session; do not start another session for a later release.
3. Inventory current pins and all pending releases before editing. Reconcile every pending and newer stable release into the same tree. For one repository, end at the newest verified stable tag; an older pending bump must not overwrite a newer verified update. An already-current pin is a no-op.
4. Verify live stable release metadata before editing. Query `https://api.github.com/repos/<owner>/<repo>/releases/latest`, check `draft`, `prerelease`, tag, release URL, and assets. Verify tag commits with `git ls-remote` when a commit pin is needed. A 404, missing release, missing asset, or unverifiable hash is an explicit no-op or owner-review item; never invent a version, URL, revision, or hash.
5. Map each repository to its actual Nix parts below. Update every relevant `version`, `src`, `url`, `rev`, `hash`, `sourceRoot`, image, flake input/comment, and lock field together. Inspect archive top-level layout and every `installPhase` source before changing `sourceRoot` or install rules.
6. For flake inputs, inspect the real input graph and lock aliases first. Update the root input with the appropriate `nix flake update <input>` or lock regeneration; verify the root input resolves the verified tag while transitive pins remain intentional. Never blindly rename or update a transitive Hermes node.
7. Run feasible checks: `nix-instantiate --parse` on every changed `.nix` file, skill frontmatter/path validation, `nixfmt --check`, `deadnix`, `statix check`, and flake lock/eval checks without deployment. Leave edits unstaged for Hermes lint/commit and owner review. Report changed files, check results, verified no-ops, and blocked items.
8. Never push, merge, run the approval gate, switch/rebuild, or restart services from this skill. `hermesHomeFiles` registration does not update the live default profile; if deployment is forbidden, leave current-profile availability as a Hermes handoff item.

## Known repository mappings

| Repository | Actual Nix parts |
| --- | --- |
| `opensec-git/Pi-Bolt` | `dendritic/packages/pi-bolt.nix` (`packages.pi`) and `dendritic/packages/pi-bolt-compiled.nix` (`packages.piCompiled`); release assets and platform hashes. |
| `NousResearch/hermes-agent` | Root `flake.nix` input `hermes-agent` and its comment; `hermesVersion` and `agentPackage` in `dendritic/nixos-modules/hermes.nix`; the root lock node may be `hermes-agent_2`. The separate transitive `hermes-agent` node belongs to `coding-agents`; preserve it unless its own source requires an update. |
| `robbyczgw-cla/hermes-ui-plus` | Gitlink `vendor/robbyczgw-cla/hermes-ui-plus`; plugin source `hermes-plugin/hermes_ui_plus` and inline plugin derivation in `hermes.nix`; npm bridge `dendritic/packages/hermes-ui-plus-bridge.nix` (`version`, tarball URL/hash, raw lockfile URL/hash, `npmDepsHash`). |
| `danbiocchi/hermes-vcc-engine` | Inline `hermes-vcc-engine` derivation in `dendritic/nixos-modules/hermes.nix`: `version`, release `url`, `hash`, and `sourceRoot`. |
| `sagarmainkar/hermes-genui` | `hermesGenuiPlugin` in `dendritic/nixos-modules/hermes.nix`: `version`, release `url`, `hash`, and `sourceRoot`; preserve desktop staging paths. |
| `dellanio/hermes-kanban-empowered` | `kanbanEmpoweredPlugin` in `dendritic/nixos-modules/hermes.nix`; update only after verifying a newer stable tag and archive layout. |
| `vectorize-io/hindsight` | Independent server/container, Python wheel, and Hermes plugin domains below; do not treat one version as the others. |
| `Giton22/hermes-herald-push` | Commit-pinned `heraldPushPlugin` in `dendritic/nixos-modules/hermes.nix`; no `releases/latest` tag means no automatic bump. |
| `soymarketing/hermes-plugin-next-prompt` | `nextPromptPlugin` in `dendritic/nixos-modules/hermes.nix`; update only after verifying a newer stable tag and archive layout. |
| `MrNutellaKeks/hermes-afterthought` | Commit-pinned `afterthoughtPlugin` in `dendritic/nixos-modules/hermes.nix`; no `releases/latest` tag means no automatic bump. |

### Hindsight version domains

- Server/container: `virtualisation.oci-containers.containers.hindsight.image` in `dendritic/nixos-modules/hermes.nix`.
- Python wheels: `hindsightClientPy` and `hindsightEmbedPy` in the same file; update each wheel `version`, wheel `url`, and `hash` only from verified PyPI artifacts.
- Hermes plugin: `hindsightPlugin` in the same file; update `version`, `src.rev`, and `src.hash` only from the exact source revision whose `hindsight-integrations/hermes/plugin.yaml` was inspected.

A Hindsight server tag does not authorize a plugin downgrade or bump. Keep each domain at its verified pin; record a mismatch for owner review instead of forcing them together.

### UI+ version domains

- App/bridge release tags and the plugin's own `plugin.yaml` version are separate domains. Inspect `hermes-plugin/hermes_ui_plus/plugin.yaml` at the exact gitlink; never infer a plugin bump from an app/bridge tag.
- Verified example: UI+ `v0.3.1` has app/bridge `0.3.1` but plugin `hermes-ui-plus` `0.3.0`; keep the plugin at `0.3.0`.

## Pi-Bolt asset special case

- Use the release tag verbatim, including its prefix. Keep both release URL templates aligned with that tag scheme; update them if the scheme changes.
- `dendritic/packages/pi-bolt.nix` app assets are `.tar.xz`. Use the xz entries from the release's actual `SHA256SUMS`, never the `.tar.gz` hashes.
- `dendritic/packages/pi-bolt-compiled.nix` `appHash` must equal the corresponding xz hash in `pi-bolt.nix`. `runtimeHash` and `kitHash` come from the `.tar.gz` runtime and kit assets. Update every supported platform, not only the host platform.
- Verify every asset URL and hash against release assets/`SHA256SUMS`. When prefetching is needed, use exactly:

  ```sh
  nix store prefetch-file --json <url> | jq -r .hash
  ```

- Never substitute a gz hash for an xz app hash or invent a missing asset hash.

## Vendor and review boundary

Do not modify vendor submodule contents in the NixConfig worktree. A required gitlink change belongs to the submodule's own reviewed workflow and the parent pointer; leave it for owner review when that workflow is not available. Unknown repositories and unverifiable releases produce an explicit no-op or owner-review result, never guessed changes.
