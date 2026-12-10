# Add wrapper modules beside home-manager

Goal: carry read-only leaf tools in wrapper derivations. Keep home-manager for the rest.

Status: planned, not started. No host changed yet.

Checked against `github:nix-community/nix-wrapper-modules` rev `04fdf55b4aaadff729e506ad4ead2809afb6ab96` on 2026-12-08.

## Why

A wrapper holds its config inside the derivation. You get four gains. A portable binary. No activation step. A cheap `nix build` test. No home-manager option surface for that tool.

The split:

| Keeps | Stays in home-manager because |
| --- | --- |
| users, activation, `systemd.user.services` | no wrapper equivalent |
| live symlinks (`mkOutOfStoreSymlink`) | a wrapper bakes the path |
| `stylix` | it is a home-manager module |
| Darwin, Droid | bwrap is Linux only, and absent |
| pi, neovim, tmux | each writes or links live config |
| Zen, Vesktop, cs2 | each writes into its own profile |

Wrapper modules take leaf tools that only read config.

## Do not move

**pi.** pi writes `auth.json`, `settings.json` and `mcp-adapter.json` at run time. The store takes no writes. Keep `pi-local` as a launcher with `PI_CODING_AGENT_DIR` in `$HOME`.

**neovim.** `neovim.nix` links `lua` and `after` from the repo. A wrapper bakes those paths, so plugin edits stop taking effect at once.

**tmux.** `tmux.nix` reads `config.lib.stylix.colors` and sets `stylix.targets.tmux.enable = false`. A wrapper needs those colors as arguments.

## Change

1. Add the input to `flake.nix`, with `nixpkgs` followed:
   ```nix
   nix-wrapper-modules = {
     url = "github:nix-community/nix-wrapper-modules";
     inputs.nixpkgs.follows = "nixpkgs";
   };
   ```
2. Add `dendritic/packages/wrappers.nix`. The flake-parts module shape applies:
   ```nix
   { inputs, ... }: {
     perSystem = { pkgs, ... }: {
       packages.btop-wrapped =
         inputs.nix-wrapper-modules.wrappers.btop.wrap {
           inherit pkgs;
           settings = { };
         };
     };
   }
   ```
   Read the module page for the program first. Option names differ per program.
3. Add `btop-wrapped` and `starship-wrapped` to Ramsay through an overlay in `dendritic/overlays.nix`. Add the overlay to `common-overlays`.
4. Set `programs.btop.enable = false` and `programs.starship.enable = false` in the host module. Install the wrapper package in its place.
5. Repeat on Goofeus after Ramsay holds. Leave MacMini and Droid alone, because bwrap is Linux only.

## Risks

- **Live edit is gone** for every moved tool. An edit becomes a rebuild.
- **Stylix colors** reach a wrapper as explicit arguments. Each moved tool needs that wiring.
- **bwrap is absent.** Upstream keeps the helper on its roadmap. The `hm-wrapper-modules` fork supplies one, but it is Linux only.
- **Eval cost.** The input needs `nixpkgs` followed, or the eval holds two nixpkgs copies.
- **The overlay is a trap.** Replacing `pkgs.btop` shifts every use, including unwrapped ones. Prefer a distinct attribute name.

## Verification

1. `bash scripts/host-sandbox.sh ramsay --tier eval`.
2. `nix build .#packages.<system>.btop-wrapped`, then run it and check the theme.
3. `bash scripts/host-sandbox.sh ramsay --tier build`.
4. `bash scripts/host-sandbox.sh --all --tier eval`.

## Rollback

Delete `dendritic/packages/wrappers.nix` and the overlay entry. Restore the `programs.*` block. Drop the input.
