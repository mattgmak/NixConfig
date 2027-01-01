{
  inputs,
  self,
  withSystem,
  ...
}:
{
  flake = {
    nixosConfigurations.Goofeus = withSystem "x86_64-linux" (
      {
        config,
        inputs',
        ...
      }:
      inputs.nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs inputs';
          inherit (config) packages common-overlays common-nixpkgs-config;
          username = "root";
          hostname = self.constants.serverName;
        };
        modules = with self.nixosModules; [
          Goofeus
          GoofeusHardware
          self.stylixCommon
          inputs.home-manager.nixosModules.home-manager
          inputs.stylix.nixosModules.stylix
          inputs.agenix.nixosModules.default
          self.nixConfig
          ncro
          caTrust
          tailscale
          fretlark
          unbound
          pihole
          glance
          arr
          transmissionGluetun
          immich
          immich-ml
          copyparty
          donetick
          dawarich
          trek
          radicale
          caddy
          resticGoofeus
          syncthing
          flakeGc
        ];
      }
    );

    homeConfigurations.Goofeus = {
      imports = with self.homeModules; [
        nixos-home
        atuin
        zoxide
        nushell
        zsh
        bash
        neovim
        starship
        yazi
        git
        delta
        gh
        direnv
        devenv
        lazygit
        btop
        bat
        nix-index-database
      ];
    };

    # Agent coding workspace: pi + tmux orchestrator.
    homeConfigurations.GoofeusAgent =
      { lib, pkgs, ... }:
      {
        imports = with self.homeModules; [
          nixos-home
          atuin
          zoxide
          nushell
          zsh
          neovim
          starship
          yazi
          git
          delta
          gh
          direnv
          devenv
          lazygit
          btop
          bat
          nix-index-database
          pi-coding-agent
          tmux
          zellij
          worktrunk
          bash
          carapace
          nixconfig-sync
        ];
        tools.nixconfigSync.enable = true;

        # Headless: no display, so the pi-ssh-image-clipboard extension owns ctrl+v.
        piCodingAgent.clipboardPasteImageKeys = [ ];

        # Agent decrypts API secrets with its own age identity (root uses the
        # ssh host key via nushell's mkIf; agent gets the dedicated key path).
        age.identityPaths = [ "/run/agenix/agent-age-key" ];

        # Empty `agents` tmux session on boot — pi started manually after attach.
        systemd.user.services.agents-tmux = {
          Unit = {
            Description = "Empty tmux session 'agents' (pi agent workspace)";
          };
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            # Panes spawned from this session inherit PATH — must include HM profile
            # bins (starship/zoxide/…) or shells break.
            # Agent user is fixed (age.identityPaths etc. assume it); login PATH is
            # ~/.nix-profile + /etc/profiles/per-user/agent + system sw.
            Environment = "PATH=/home/agent/.nix-profile/bin:/etc/profiles/per-user/agent/bin:/run/current-system/sw/bin:/usr/bin:/bin";
            ExecStart = "-${lib.getExe pkgs.tmux} new-session -d -s agents";
          };
          Install = {
            WantedBy = [ "default.target" ];
          };
        };
      };

    nixosModules.Goofeus =
      {
        config,
        lib,
        pkgs,
        username,
        hostname,
        common-overlays,
        common-nixpkgs-config,
        ...
      }:
      {
        age.secrets.nix-builder-key = {
          file = ../../secrets/nix-builder-goofeus.age;
          mode = "0400";
        };

        # Agent user's age identity: encrypted private key (recipients: Goofeus
        # host key + GoofyDeskyRoot), decrypted by root at activation, made
        # readable by agent so home-manager's age.identityPaths can use it.
        age.secrets.agent-age-key = {
          file = ../../secrets/agent-age-key.age;
          owner = "agent";
          group = "agent";
          mode = "0400";
        };

        nix.settings = {
          # Headless host: everything re-fetchable from cache.nixos + the ramsay
          # binary cache, so let GC collect outputs here. keep-derivations stays
          # true (global) so `nix log` and rebuild refs keep working.
          keep-outputs = lib.mkForce false;
          secret-key-files = [ config.age.secrets.nix-builder-key.path ];
          trusted-users = lib.mkAfter [
            "root"
            "goofy"
            "agent"
            "@wheel"
          ];
        };

        nix.distributedBuilds = true;
        nix.buildMachines = [
          (self.mkBuilder self.builderSites.ramsay {
            sshKey = "/root/.ssh/id_ed25519_nix";
          })
        ];

        nixpkgs.overlays = common-overlays;
        nixpkgs.config = common-nixpkgs-config;

        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          extraSpecialArgs = {
            inherit
              hostname
              username
              ;
          };
          backupFileExtension = "hm-backup-1";
        };
        boot = {
          loader = {
            systemd-boot = {
              # Use the systemd-boot EFI boot loader.
              enable = true;
            };
            efi = {
              canTouchEfiVariables = true;
            };
          };
          initrd = {
            availableKernelModules = [
              "xhci_pci"
              "ahci"
              "usbhid"
              "usb_storage"
              "sd_mod"
            ];
            kernelModules = [ ];
          };
          kernelModules = [ "kvm-intel" ];
          extraModulePackages = [ ];
        };

        networking = {
          hostName = hostname;
          firewall = {
            enable = true;
          };
          networkmanager = {
            # Configure network connections interactively with nmcli or nmtui.
            enable = true;
          };
          # unbound answers queries for Goofeus and does not serve the ts.net zone,
          # so pin Ramsay to its tailnet IPv4 for ssh and HTTP alike.
          extraHosts = ''
        100.76.193.66 ramsay.dab-octatonic.ts.net ramsay
        '';
        };



        environment = {
          sessionVariables =
            let
              homeDir = if username == "root" then "/root" else "/home/${username}";
            in
            {
              NH_OS_FLAKE = "${homeDir}/NixConfig";
            };
          shells = with pkgs; [
            nushell
            zsh
            bash
          ];
          shellAliases = {
            # nixpkgs defaults this to `ls -alh` in /etc/zshrc, and an alias
            # shadows the lazygit shell function of the same name.
            l = null;
          };
          systemPackages = with pkgs; [
            fzf
            ripgrep
            zip
            unzip
            nh
            nvd
            nix-output-monitor
            dua
            lazyjournal
            btop
            powertop
            lazydocker
            systemctl-tui
            jq
          ];
          # Client TERMs (xterm-ghostty, xterm-kitty, wezterm, …) have no terminfo
          # entry in the system profile, so TUIs fail or degrade on them.
          enableAllTerminfo = true;
        };
        programs = {
          zsh = {
            enable = true;
          };
          ssh = {
            # ssh matches known_hosts entries by the name on the command line, so the
            # FQDN and the tailnet IP each need one. nix buildMachines passes
            # publicHostKey, but plain ssh from this host reads this file instead.
            knownHosts = with self.sshKeys; {
              ramsay = {
              hostNames = [ "ramsay.dab-octatonic.ts.net" ];
              publicKey = Ramsay;
              };
              ramsay-ip = {
              hostNames = [ "100.76.193.66" ];
              publicKey = Ramsay;
              };
            };
          };
          nix-ld = {
            # This host skips nixosModules.common, so nix-ld is not inherited from it.
            # Needed because pi is the native Pi-Bolt ELF, which hardcodes the generic
            # /lib64/ld-linux-x86-64.so.2 interpreter that NixOS only provides as a stub.
            enable = true;
          };
        };

        # Set your time zone.
        time.timeZone = "Asia/Hong_Kong";

        # Select internationalisation properties.
        i18n.defaultLocale = "en_HK.UTF-8";

        security.sudo = {
          enable = true;
          wheelNeedsPassword = false;

          # agent cannot join wheel: wheel is passwordless above, which the agent
          # workspace spec forbids. A PASSWD rule grants the same interactive-prompt
          # behaviour without inheriting that. Needed because nh elevates per command
          # (profile set, switch-to-configuration, bootloader), so allowing "nh" alone
          # would not cover the elevated steps.
          extraRules = [
            {
              users = [ "agent" ];
              commands = [
                {
                  command = "ALL";
                  options = [ "PASSWD" ];
                }
              ];
            }
          ];
        };


        users = {
          users = {
            # Define a user account. Don't forget to set a password with ‘passwd’.
            ${username} = {
              shell = pkgs.zsh;
              openssh.authorizedKeys.keys = with self.sshKeys; [
              GoofyDesky
              GoofyEnvy
              Droid
              RamsayAgentSsh
              ];
            };
            # Agent coding workspace user (AFK / phone-driven pi).
            agent = {
              isNormalUser = true;
              extraGroups = [ "networkmanager" ];
              shell = pkgs.zsh;
              openssh.authorizedKeys.keys = with self.sshKeys; [
              GoofyDesky
              GoofyEnvy
              Droid
              ];
            };
          };
          groups = {
            # Primary group for the agent user (agenix chowns agent-age-key to
            # agent:agent; isNormalUser alone does not create a same-named group).
            agent = { };
          };
        };




        services = {
          # Enable the OpenSSH daemon.
          openssh = {
            enable = true;
            # sshd copies no variables by default (TERM always arrives), so COLORTERM
            # never reaches remote TUIs — nvim gates truecolor on it, tcell too.
            settings.AcceptEnv = [
            "COLORTERM"
            "TERM_PROGRAM"
            ];
          };
          transmissionGluetun = {
            enable = true;
            serverRegions = "Netherlands";
          };
          immich-ml = {
            enable = true;
          };
        };


        home-manager.users.${username} = self.homeConfigurations.Goofeus;
        home-manager.users.agent = self.homeConfigurations.GoofeusAgent;

        swapDevices = [
          {
            device = "/swapfile";
            size = 4 * 1024;
          }
        ];
        powerManagement.powertop.enable = true;

        virtualisation.docker.enable = true;
        virtualisation.podman.enable = true;




        system.stateVersion = "26.05";
      };

    # Do not modify this module!  It was generated by ‘nixos-generate-config’
    # and may be overwritten by future invocations.  Please make changes
    # to /etc/nixos/configuration.nix instead.
    nixosModules.GoofeusHardware =
      {
        config,
        lib,
        modulesPath,
        ...
      }:
      {
        imports = [
          (modulesPath + "/installer/scan/not-detected.nix")
        ];


        fileSystems."/" = {
          device = "/dev/disk/by-label/NIXROOT";
          fsType = "ext4";
        };

        fileSystems."/boot" = {
          device = "/dev/disk/by-label/NIXBOOT";
          fsType = "vfat";
          options = [
            "fmask=0022"
            "dmask=0022"
          ];
        };

        fileSystems."/mnt/2TBSeagateHDD" = {
          device = "/dev/disk/by-label/2TBSeagateHDD";
          fsType = "ext4";
          options = [
            "defaults"
            "users"
            "nofail"
          ];
        };

        nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
        hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
      };

  };
}
