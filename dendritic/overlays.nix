{ inputs, self, ... }:
{
  perSystem =
    { system, ... }:
    let
      # TODO: drop once nixpkgs ships node 24.22.1 in the binary cache.
      # nixpkgs nodejs_24 is 24.21.0 and embeds the revoked emSign ECC Root CA - G3,
      # so use the upstream build. nixpkgs nodejs_22 is 22.23.4, the first fixed 22.x
      # release, so it needs no pin. New attribute only: overriding nodejs_24 would
      # rehash every nixpkgs package that depends on it.
      nodeBinOverlay =
        _final: prev:
        prev.lib.optionalAttrs
          (builtins.elem prev.stdenv.hostPlatform.system [
            "aarch64-darwin"
            "x86_64-linux"
          ])
          {
            node-bin = self.packages.${system}.node-bin;
          };

      # Tailscale 1.106.7 is not indexed yet. Keep the multiverse Go 1.27.5
      # toolchain and replace only the package source.
      tailscaleOverlay =
        _final: prev:
        prev.lib.optionalAttrs
          (builtins.elem prev.stdenv.hostPlatform.system [
            "aarch64-darwin"
            "aarch64-linux"
            "x86_64-linux"
          ])
          {
            tailscale = self.legacyPackages.${system}.mv.tailscale.tailscale.overrideAttrs (_old: {
              version = "1.106.7";
              __intentionallyOverridingVersion = true;
              src = prev.fetchFromGitHub {
                owner = "tailscale";
                repo = "tailscale";
                tag = "v1.106.7";
                hash = "sha256-0fFPkP7hytkOu9AYaIQ+3AgLQ5Bxn+7mk3fOWh9bnlQ=";
              };
            });
          };

      # Makes a branch worktree as agent, so hermes can run step 1 of the
      # nixconfig-worktree flow. See dendritic/packages/create-worktree.nix.
      createWorktreeOverlay = _final: _prev: {
        createWorktree = self.packages.${system}.createWorktree;
      };

      # pi for the hermes user, built from the same compiled derivation as the
      # agent user's pi. See dendritic/packages/pi-local.nix.
      piLocalOverlay = _final: _prev: {
        piLocal = self.packages.${system}.piLocal;
      };

      # The Hermes UI+ bridge for both Hermes tenants. See
      # dendritic/packages/hermes-ui-plus-bridge.nix.
      hermesUiPlusBridgeOverlay = _final: _prev: {
        hermesUiPlusBridge = self.packages.${system}.hermesUiPlusBridge;
      };

      # The autonomous deploy helpers for the hermes user. See
      # dendritic/packages/ramsay-deploy.nix.
      ramsayDeployOverlay = _final: _prev: {
        ramsayDeploy = self.packages.${system}.ramsayDeploy;
      };

      # Routes open and copy to the ssh client that owns the clipboard.
      # See dendritic/packages/tmux-bridge.nix.
      tmuxBridgeOverlay = _final: _prev: {
        tmuxBridge = self.packages.${system}.tmuxBridge;
      };

      # The bladebro browser driver. See dendritic/packages/bladebro.nix.
      bladebroOverlay = _final: _prev: {
        bladebro = self.packages.${system}.bladebro;
      };

      bloodBrowserOverlay = _final: _prev: {
        bloodBrowser = self.packages.${system}.blood-browser;
      };

      # TODO: drop once the nixpkgs pin ships btop 1.4.8 (pin 3ec636362e18 has 1.4.7).
      # 1.4.8 adds the amdgpu sysfs backend (PR #1661), which reports the Strix Halo
      # iGPU busy/temp/watts without rocm-smi or /dev/kfd access.
      iosevkaCharonOverlay = _final: _prev: {
        iosevka-charon = self.packages.${system}.iosevka-charon;
      };

      # mv.vesktop builds 1.7.2 from source with nixpkgs electron 45. The
      # outer wrapper keeps the session type and Wayland flags for every
      # launch path.
      vesktopOverlay =
        _final: prev:
        prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
          vesktop = (self.legacyPackages.${system}.mv.vesktop.vesktop).overrideAttrs (old: {
            postFixup = old.postFixup + ''
              wrapProgram $out/bin/vesktop \
                --set XDG_SESSION_TYPE wayland \
                --add-flags "--ozone-platform=wayland --enable-wayland-ime"
            '';
          });
        };

      btopOverlay = _final: prev: {
        btop = prev.btop.overrideAttrs (_old: {
          version = "1.4.8";
          __intentionallyOverridingVersion = true;
          src = prev.fetchFromGitHub {
            owner = "aristocratos";
            repo = "btop";
            tag = "v1.4.8";
            hash = "sha256-NujxQ6d8K+cRlwPfcoJk9XC0GDeh6Omx8x+WkCbxTcs=";
          };
        });
      };

      # Linux 7.4 from mv.linux pin: kernel perf A/B and gfx1151 pipe1 gate.
      # TODO: drop once the nixpkgs pin ships 7.4 or newer.
      linuxOverlay = _final: _prev: {
        linux_7_4 = self.legacyPackages.${system}.mv.linux.linux_7_4;
      };

      # Croc 11.6.5 from the mv.croc pin: v11.6.0 fixes the late-probe crash
      # (schollz/croc#1396). TODO: drop once the nixpkgs pin ships croc 11.6.5.
      crocOverlay = _final: _prev: {
        croc = self.legacyPackages.${system}.mv.croc.croc;
      };

      # bun 1.4.4 from the mv.bun pin: 1.4.2 embeds the revoked emSign ECC Root
      # CA - G3. TODO: drop once the nixpkgs pin ships bun 1.4.4.
      bunOverlay = _final: _prev: {
        bun = self.legacyPackages.${system}.mv.bun.bun;
      };

      # OrcaSlicer 2.5.3 from the mv.orca pin: the nixpkgs pin ships 2.4.2.
      # TODO: drop once the nixpkgs pin ships orca-slicer 2.5.3.
      orcaSlicerOverlay =
        _final: prev:
        prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
          orca-slicer = self.legacyPackages.${system}.mv.orca.orca-slicer;
        };

      # hunk 0.26 from the mv.hunk pin: the nixpkgs pin ships hunk 0.20.1.
      # TODO: drop once the nixpkgs pin ships hunk 0.26 or newer.
      hunkOverlay = _final: _prev: {
        hunk = self.legacyPackages.${system}.mv.hunk.hunk;
      };

      # lazygit 0.68 from the mv.lazygit pin: the nixpkgs pin ships lazygit 0.64.1.
      # TODO: drop once the nixpkgs pin ships lazygit 0.68 or newer.
      lazygitOverlay = _final: _prev: {
        lazygit = self.legacyPackages.${system}.mv.lazygit.lazygit;
      };

      # TODO: drop once multiverse indexes podman 6.2.1. podman 5.8.9 fails with
      # EOVERFLOW when it writes /etc/mtab into images whose paths carry gid 65534,
      # so the searxng and halogen units never start.
      podmanOverlay = _final: _prev: {
        podman = inputs.podman-pkgs.legacyPackages.${_final.system}.podman;
      };

      # Shared overlay stack: Hyprland packages (gcc16Stdenv).
      hyprlandBaseOverlays = [ inputs.hyprland.overlays.hyprland-packages ];

      hyprlandPackagesOverlay =
        _final: _prev:
        let
          hyprPkgs = import inputs.hyprland.inputs.nixpkgs {
            inherit system;
            config.allowUnfree = true;
            overlays = hyprlandBaseOverlays ++ [
              inputs.hyprland.overlays.hyprland-extras
            ];
          };
          # Plugins must use the same glazed hyprland — flake inputs build broken hyprland otherwise.
          pluginPkgs = import inputs.hyprland.inputs.nixpkgs {
            inherit system;
            config.allowUnfree = true;
            overlays = hyprlandBaseOverlays ++ [
              inputs.hyprland-plugins.overlays.hyprland-plugins
              inputs.hyprgrass.overlays.hyprgrass
            ];
          };
        in
        {
          inherit (hyprPkgs) hyprland xdg-desktop-portal-hyprland;
          hyprlandPlugins = pluginPkgs.hyprlandPlugins or { };
        };
    in
    {
      common-overlays = [
        hyprlandPackagesOverlay
        (_: _: {
          ghostty = inputs.ghostty.packages.${system}.default;
        })
        nodeBinOverlay
        tailscaleOverlay
        createWorktreeOverlay
        piLocalOverlay
        hermesUiPlusBridgeOverlay
        bladebroOverlay
        bloodBrowserOverlay
        tmuxBridgeOverlay
        ramsayDeployOverlay
        btopOverlay
        linuxOverlay
        iosevkaCharonOverlay
        vesktopOverlay
        crocOverlay
        bunOverlay
        orcaSlicerOverlay
        hunkOverlay
        lazygitOverlay
        podmanOverlay
        self.vtmuxOverlay
        (_final: super: {
          direnv = super.direnv.overrideAttrs (_: {
            doCheck = false;
          });
          # test-buffer aborts (SIGABRT) at 5.20.0; upstream test regression at this pin.
          gtksourceview5 = super.gtksourceview5.overrideAttrs (_: {
            doCheck = false;
          });
        })
        inputs.nix4vscode.overlays.default
        inputs.coding-agents.overlays.default
        # Last so it wins over coding-agents' own pi-coding-agent tweaks: swap the node
        # build for the native Pi binary, which ships bin/pi for exactly this.
        # The compiled binary is the default on both supported systems.
        (_final: _super: {
          pi-coding-agent =
            if
              builtins.elem system [
                "x86_64-linux"
                "aarch64-darwin"
              ]
            then
              self.packages.${system}.piCompiled
            else
              self.packages.${system}.pi;
        })
      ];

      common-nixpkgs-config = {
        allowUnfree = true;
      };
    };
}
