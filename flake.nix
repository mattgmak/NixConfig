{
  description = "NixOS config flake";
  inputs = {
    self.submodules = true;
    import-tree.url = "github:vic/import-tree";
    flake-parts.url = "github:hercules-ci/flake-parts";
    nixpkgs = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };
    multiverse = {
      url = "github:fzakaria/nixpkgs-multiverse";
    };
    # vtmux drop-in: Rust tmux 3.8 reimplementation. Pin carries zig_0_17 0.17.0.
    vtmux = {
      url = "github:martintrojer/vtmux/56838319224e7fce5e50294aaca4e6d6e6f4672b";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # TODO: drop once multiverse indexes podman 6.2.1; used by podmanOverlay.
    podman-pkgs.url = "github:NixOS/nixpkgs/478c8314389ef60a6286b825d8ab363ab62f73bd";
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      # url = "github:SoumyabrataBanik/flake-zen-browser";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin.url = "github:nix-darwin/nix-darwin/master";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    hyprland.url = "github:hyprwm/Hyprland?ref=v0.57.1";
    hyprland-plugins = {
      url = "github:hyprwm/hyprland-plugins?ref=v0.57.0";
      inputs.hyprland.follows = "hyprland";
    };
    hyprgrass = {
      url = "github:horriblename/hyprgrass?ref=hl-0.57.1";
      inputs.hyprland.follows = "hyprland";
    };

    xremap-flake.url = "github:xremap/nix-flake";
    xremap-flake.inputs.nixpkgs.follows = "nixpkgs";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-wsl = {
      url = "github:nix-community/nixos-wsl";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    mac-app-util.url = "github:hraban/mac-app-util";
    mac-app-util.inputs.nixpkgs.follows = "nixpkgs";

    xdg-termfilepickers = {
      url = "github:Guekka/xdg-desktop-portal-termfilepickers";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sherlock = {
      url = "github:Skxxtz/sherlock";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    wiremix = {
      url = "github:tsowell/wiremix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix4vscode = {
      url = "github:nix-community/nix4vscode";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    caelestia-shell = {
      url = "github:caelestia-dots/shell/v2.5.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.quickshell.follows = "quickshell";
    };

    quickshell = {
      url = "git+https://git.outfoxxed.me/quickshell/quickshell?rev=4f508be500dea6e5732cc3d50382a0048b17e7b1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # nixpkgs-xr.url = "github:nix-community/nixpkgs-xr";

    ghostty = {
      url = "github:ghostty-org/ghostty?ref=v1.4.0";
      inputs.home-manager.follows = "home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-gaming.url = "github:fufexan/nix-gaming";
    nix-gaming.inputs.nixpkgs.follows = "nixpkgs";

    # Stable nixpkgs for nix-on-droid modules; droid apps use mv.unstable via pkgs below.
    nixpkgs-droid.url = "github:nixos/nixpkgs/nixos-24.05";

    nix-on-droid = {
      url = "github:nix-community/nix-on-droid/master";
      inputs.nixpkgs.follows = "nixpkgs-droid";
      inputs.home-manager.follows = "home-manager";
    };

    worktrunk = {
      url = "github:max-sixty/worktrunk";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    whisper-dictation = {
      url = ./vendor/mattgmak/whisper-dictation;
      inputs.nixpkgs.follows = "nixpkgs";
    };

    woomer = {
      url = ./vendor/mattgmak/woomer;
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # tree-sitter flake removed — neovim uses pkgs.tree-sitter (nixpkgs, hydra-cached)

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    coding-agents = {
      url = "github:kissgyorgy/coding-agents";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hermes-agent = {
      # v0.23.6. The stable tag carries the patchelf fix for NixOS/patchelf#674
      # from the canary line, and the fix for the orphaned include_editorial
      # kwarg that made GET /v1/skills answer 500.
      url = "github:NousResearch/hermes-agent/v1.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hermes-webui = {
      url = "github:nesquena/hermes-webui/v0.52.544";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    codegraph = {
      url = "github:mattgmak/codegraph/implement-nix-flake-support";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    copyparty = {
      url = "github:9001/copyparty";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agent-sesh = {
      url = ./vendor/mattgmak/agent-sesh;
      inputs.nixpkgs.follows = "nixpkgs";
    };

    tmux-powerkit = {
      url = "github:fabioluciano/tmux-powerkit/v7.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    trek-src = {
      url = "github:liketrek/TREK/2bcfc1bfcbbff0affd097c0f789c835396389572";
      flake = false;
    };

    # No inputs.nixpkgs.follows: the cached gfx1151 kernels come from its own pin.
    # The vendored LFM3 extension must declare the extension API major.minor that this gufo ships.
    gufo.url = "github:gufo-org/gufo/v0.41.0";

  };

  outputs =
    {
      import-tree,
      flake-parts,
      nix-on-droid,
      ...
    }@inputs:
    let
      lib = inputs.nixpkgs.lib;
      flake = flake-parts.lib.mkFlake { inherit inputs; } (
        (import-tree.filterNot (path: lib.hasInfix "/vendor/" path || lib.hasInfix "/hyprland/lua/" path))
          ./dendritic
      );
    in
    flake
    // {
      nixOnDroidConfigurations.default = nix-on-droid.lib.nixOnDroidConfiguration {
        pkgs = flake.legacyPackages.aarch64-linux.mv.droid;
        modules = [ flake.nixOnDroidConfiguration ];
      };

      # x86_64 AVD. On-device (upstream release-24.05 README):
      # Use `nix-on-droid switch --flake path/to/flake#device` to build and activate your configuration (`path/to/flake#device`
      # will expand to `.#nixOnDroidConfigurations.device`). If you run `nix-on-droid switch --flake path/to/flake`, the
      # `default` configuration will be used.
      nixOnDroidConfigurations.x86-avd = nix-on-droid.lib.nixOnDroidConfiguration {
        pkgs = flake.legacyPackages.x86_64-linux.mv.droid;
        modules = [ flake.nixOnDroidConfiguration ];
      };
    };
}
