# Ramsay — Strix Halo LLM server (FaEX1). Bare-min phase-1: root HM, SSH, Tailscale, disko btrfs.
#
# Install from GoofyDesky (980 PRO by-id; Desky OS disk untouched):
#   cd ~/NixConfig
#   export AGE_IDENTITY_FILE=$HOME/.ssh/id_ed25519
#   sudo -E nix run github:nix-community/nixos-anywhere -- \
#     --flake '.#Ramsay' \
#     --target-host root@127.0.0.1 \
#     --phases disko,install \
#     --build-on remote
# Skip kexec+reboot: target is localhost — default phases reboot Desky.
#
# Post-install switch from minimal ISO (SSD at /mnt):
#   rsync -av ~/NixConfig/ nixos@<ip>:/tmp/NixConfig/
#   sudo mount --bind /tmp/NixConfig /mnt/root/NixConfig
#   sudo nixos-enter --root /mnt -- bash -lc '
#     cd /root/NixConfig
#     nixos-rebuild switch --flake ".#Ramsay" --install-bootloader
#   '
# Host SSH keys: local generateHostKeys (not agenix).
{
  inputs,
  self,
  withSystem,
  ...
}:
let
  hostname = self.constants.ramsayName;
  # Stable across machines — follows the physical 980 PRO, not a slot name.
  ramsayDisk = "/dev/disk/by-id/nvme-Samsung_SSD_980_PRO_2TB_S6B0NL0TB25886K";
in
{
  flake = {
    nixosConfigurations.Ramsay = withSystem "x86_64-linux" (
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
          inherit hostname;
        };
        modules = with self.nixosModules; [
          Ramsay
          RamsayDisko
          RamsayHardware
          self.stylixCommon
          inputs.disko.nixosModules.disko
          inputs.home-manager.nixosModules.home-manager
          inputs.stylix.nixosModules.stylix
          inputs.agenix.nixosModules.default
          self.nixConfig
          caTrust
          tailscale
          gufo
          inference
          resticRamsay
          immich-ml
          strixHaloMemory
          cpuIdlePower
          hermes
          copyparty-client
          syncthing
          ({
            config,
            ...
          }: {
            # copyparty on Goofeus, on-demand WebDAV via copyparty-mount (see programs.copyparty-client).
            age.secrets.copyparty-goofy-pass = {
              file = ../../secrets/copyparty-goofy-pass.age;
              owner = "agent";
              mode = "0400";
            };

            programs.copyparty-client = {
              enable = true;
              url = "https://copyparty.dab-octatonic.ts.net/";
              mountPoint = "/mnt/copyparty";
              passwordFile = config.age.secrets.copyparty-goofy-pass.path;
              webdavUser = "goofy";
              localUser = "agent";
            };
          })
          # qemu-vm.nix forces swapDevices = [], so zswap's swap-device assertion fails in the VM variant.
          {
            virtualisation.vmVariant = {
              boot.zswap.enable = inputs.nixpkgs.lib.mkForce false;
            };
          }
        ];
      }
    );

    homeConfigurations.Ramsay = {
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
    homeConfigurations.RamsayAgent =
      { lib, pkgs, config, ... }:
      let
        # Panes spawned from a systemd-started tmux server inherit its PATH — must
        # include HM profile bins (starship/zoxide/…) or shells break.
        tmuxServicePath = "PATH=/home/agent/.nix-profile/bin:/etc/profiles/per-user/agent/bin:/run/current-system/sw/bin:/usr/bin:/bin";

        # btop has no NPU panel, so the second window runs amdtop for the XDNA side.
        # The windows run the tools directly: closing the tool closes the window.
        monitorTmux = pkgs.writeShellScript "monitor-tmux" ''
          set -eu
          tmux=${lib.getExe pkgs.tmux}

          $tmux has-session -t monitor 2>/dev/null && exit 0
          $tmux new-session -d -s monitor -n btop '${config.programs.btop.package}/bin/btop'
          $tmux new-window -d -t monitor -n amdtop '${pkgs.amdtop}/bin/amdtop'
        '';
      in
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
          kdeconnect
        ];
        tools.nixconfigSync.enable = true;

        # Headless: no display, so the pi-ssh-image-clipboard extension owns ctrl+v.
        piCodingAgent.clipboardPasteImageKeys = [];

        # pi's X11 clipboard backend for the ssh -X route. wl-clipboard needs a
        # live compositor, so it cannot serve a headless host.
        # android-tools gives adb. pi drives the phone with `adb connect` against
        # its tailnet address, so no USB attach and no udev rule is involved.
        home.packages = with pkgs; [
          android-tools
          xclip
        ];

        # Headless: no tray, so the indicator unit fails. Start kdeconnectd from
        # default.target, not the module's graphical-session.target.
        # kdeconnectd links QtWidgets and aborts with no display, so give Qt the
        # offscreen platform.
        services.kdeconnect.indicator = lib.mkForce false;
        systemd.user.services.kdeconnect = {
          Service.Environment = [ "QT_QPA_PLATFORM=offscreen" ];
          Install.WantedBy = lib.mkForce [ "default.target" ];
        };

        # Agent decrypts API secrets with its own age identity.
        age.identityPaths = [ "/run/agenix/agent-ramsay-age-key" ];

        # Empty `agents` tmux session on boot — pi started manually after attach.
        systemd.user.services.agents-tmux = {
          Unit = {
            Description = "Empty tmux session 'agents' (pi agent workspace)";
          };
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            Environment = tmuxServicePath;
            # A live session makes new-session fail, and home-manager activation
            # aborts on a degraded unit. Ignore that exit.
            ExecStart = "-${lib.getExe pkgs.tmux} new-session -d -s agents";
          };
          Install = {
            WantedBy = [ "default.target" ];
          };
        };

        systemd.user.services.monitor-tmux = {
          Unit = {
            Description = "tmux session 'monitor' with btop and amdtop";
            # One tmux server serves both units, so order them: two parallel
            # new-session calls can race the server startup. Wants not Requires —
            # the monitor session should not depend on agents.
            After = [ "agents-tmux.service" ];
            Wants = [ "agents-tmux.service" ];
          };
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            Environment = tmuxServicePath;
            ExecStart = "${monitorTmux}";
          };
          Install = {
            WantedBy = [ "default.target" ];
          };
        };
      };

    nixosModules.Ramsay =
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
      let
        halogenSignalPack = "/var/lib/inference/models/halogen-signal";
        halogenThinkingcapPack = "/var/lib/inference/models/halogen-thinkingcap";
        halogenCacheRoot = "/var/lib/inference/halogen-cache";
        halogenRecordRoot = "/var/lib/inference/halogen-records";

        # The two stacks differ in four values only. The rest is the tuning set
        # the bench ran with success.
        halogenContainer =
          {
            enginePort,
            apiPort,
            modelId,
            checkpoint,
            packDir,
            stack,
          }:
          {
            image = "ghcr.io/peonist-ai/halogen-flash-server:0.22.2";
            # Host networking shares the host stack, so the API answers the
            # tailnet. The engine keeps its loopback bind, because the engine
            # protocol has no authentication.
            networks = [ "host" ];
            devices = [
              "/dev/kfd"
              "/dev/dri"
            ];
            volumes = [
              "${packDir}:/models:ro"
              "${halogenCacheRoot}/${stack}:/cache"
              "${halogenRecordRoot}/${stack}:/records"
            ];
            extraOptions = [
              "--group-add=keep-groups"
              "--ipc=host"
              "--ulimit=memlock=-1:-1"
              # Cap the engine so a runaway KV pool dies inside its own cgroup
              # instead of pushing the whole host into a stall. The server locks
              # 66 GiB of weights, so reclaim cannot take them. High water was
              # 72.7 GiB, so 80 GiB leaves room. An equal swap cap disables swap:
              # the server dies inside its cgroup and the host avoids reclaim.
              "--memory=80g"
              "--memory-swap=80g"
            ];
            environment = {
              HALOGEN_PORT = toString enginePort;
              HALOGEN_API_PORT = toString apiPort;
              HALOGEN_MODEL_ID = modelId;
              HALOGEN_CHECKPOINT = checkpoint;
              HALOGEN_NGRAM_TABLE = "/models/qwen38-flash-next-ngram.hgn";
              HALOGEN_VISION_TOWER = "1";
              HALOGEN_CTX = "131072";
              HALOGEN_MAX_TOK = "16384";
              HALOGEN_KV_SLOTS = "4";
              # Each live conversation holds prompt + max_tokens between turns.
              # Five agent conversations filled the old 262144 pool and evicted
              # each other's prefix. KV8 halves a position's bytes, so 524288
              # costs about 1 GiB more than the old pool did in bf16.
              HALOGEN_KV8 = "1";
              HALOGEN_KV_POOL_POSITIONS = "524288";
              HALOGEN_PROMPT_CACHE = "2";
              # A conversation the pool forgot restores from disk. This needs
              # O_DIRECT, so the mount must not compress the files.
              HALOGEN_CACHE_DIR = "/cache";
              HALOGEN_CACHE_DISK_GIB = "64";
              # Per-request lines, no prompt or reply text.
              HALOGEN_RECORD_DIR = "/records";
              HALOGEN_RECORD_TEXT = "none";
              # Parent plus forked subagents: keeps the parent's resume point
              # when two children store theirs. Raises the entry count to 32.
              HALOGEN_CACHE_BRANCHES = "3";
              # Stops the kernel reclaiming weight pages for ngram rows, which
              # makes the driver remove and restore the engine mapping.
              HALOGEN_WEIGHTS_LOCK = "1";
            };
          };
      in
      {
        # Agent user's age identity: encrypted private key, decrypted by root at
        # activation, made readable by agent so HM age.identityPaths can use it.
        age.secrets."agent-ramsay-age-key" = {
          file = ../../secrets/agent-ramsay-age-key.age;
          owner = "agent";
          group = "agent";
          mode = "0400";
        };

        # Root-owned: sshd reads the crypt hash, the agent user never does.
        age.secrets."agent-password" = {
          file = ../../secrets/agent-password.age;
          owner = "root";
          group = "root";
          mode = "0400";
        };

        age.secrets.nix-builder-key = {
          file = ../../secrets/nix-builder-ramsay.age;
          owner = "root";
          group = "root";
          mode = "0400";
        };

        nix.settings.trusted-users = lib.mkAfter [
          "root"
          "goofy"
          "agent"
          "@wheel"
        ];
        nix.settings.secret-key-files = [ config.age.secrets.nix-builder-key.path ];
        nix.settings.max-jobs = 10;

        # Serves the paths Ramsay builds so Envy and Droid download them. Port 8181
        # belongs to inference, so the cache listens on the module default port.
        services.nix-serve = {
          enable = true;
          package = pkgs.haskellPackages.nix-serve-ng;
          port = 5000;
          openFirewall = true;
          secretKeyFile = config.age.secrets.nix-builder-key.path;
        };

        # Installs org.freedesktop.secrets.service, so the session bus can start
        # gnome-keyring-daemon on demand. libsecret clients fail with no provider.
        services.gnome.gnome-keyring.enable = true;

        # common.nix covers login, gdm, and hyprlock only, so an SSH session leaves
        # the keyring locked. This adds pam_gnome_keyring.so to /etc/pam.d/sshd.
        security.pam.services.sshd.enableGnomeKeyring = true;

        boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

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

        boot.loader.systemd-boot.enable = true;
        boot.loader.efi.canTouchEfiVariables = true;

        networking.hostName = hostname;
        networking.firewall = {
          enable = true;
          allowedTCPPortRanges = [
            # KDE Connect
            {
              from = 1714;
              to = 1764;
            }
          ];
          allowedUDPPortRanges = [
            # KDE Connect
            {
              from = 1714;
              to = 1764;
            }
          ];
        };
        networking.networkmanager.enable = true;

        environment.sessionVariables = {
          NH_OS_FLAKE = "/root/NixConfig";
        };
        environment.shells = with pkgs; [
          nushell
          zsh
          bash
        ];
        # nixpkgs defaults this to `ls -alh` in /etc/zshrc and /etc/bashrc, and an
        # alias shadows the lazygit shell function of the same name.
        environment.shellAliases.l = null;
        # Per-user profiles give root and hermes no git config, and a shared repo
        # needs one entry per path. /etc/gitconfig covers every user at once.
        programs.git = {
          enable = true;
          config.safe.directory = "*";
        };
        programs.zsh.enable = true;

        time.timeZone = "Asia/Hong_Kong";
        i18n.defaultLocale = "en_HK.UTF-8";

        security.sudo = {
          enable = true;
          wheelNeedsPassword = false;

          # agent cannot join wheel: wheel is passwordless above, which the agent
          # workspace spec forbids. nh elevates per command, so a PASSWD rule is
          # required instead of allowing "nh" alone.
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
            # The approval pane runs these two without a password, so a phone
            # approval needs no typed secret. Keep them in a rule of their own,
            # after the ALL rule. sudo emits one line per rule and sorts the
            # command specs by option, so a NOPASSWD spec listed before
            # "PASSWD: ALL" loses to it.
            {
              users = [ "agent" ];
              commands = [
                {
                  command = "/run/current-system/sw/bin/ramsay-deploy-approve";
                  options = [ "NOPASSWD" ];
                }
                {
                  command = "/run/current-system/sw/bin/ramsay-deploy-switch";
                  options = [ "NOPASSWD" ];
                }
              ];
            }
          ];
        };

        environment.systemPackages = with pkgs; [
          inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.agenix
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
          systemctl-tui
          jq
          # CPU + APU + Strix Halo XDNA NPU TUI: btop has no NPU panel.
          amdtop
          croc
        ];

        users.users.${username} = {
          shell = pkgs.zsh;
          openssh.authorizedKeys.keys = with self.sshKeys; [
            Goofeus
            GoofeusRoot
            GoofeusNix
            GoofyDesky
            GoofyEnvy
            GoofyEnvyNix
            Droid
            MacMini
          ];
        };

        # Agent coding workspace user (AFK / phone-driven pi).
        users.users.agent = {
          isNormalUser = true;
          # Private primary group (agent:agent). The hermes gateway's owner
          # check rejects a group-writable state dir whose group is not the
          # owner's private group, and upstream creates .hermes as 2770.
          group = "agent";
          # Group members traverse here to reach the shared repo. Never group-writable:
          # sshd StrictModes rejects keys from a group-writable home.
          homeMode = "0750";
          # Home Manager user activation needs a live user manager. Without linger,
          # user@1000 dies on logout and /run/user/1000/bus goes stale.
          linger = true;
          # Second SSH factor. A password alone stays useless without the key.
          hashedPasswordFile = config.age.secrets."agent-password".path;
          # render opens /dev/kfd and the render nodes, so the agent runs GPU
          # benchmarks without root. systemd-journal grants the system journal,
          # so crash triage needs no sudo.
          extraGroups = [
            "networkmanager"
            "render"
            "systemd-journal"
          ];
          shell = pkgs.zsh;
          openssh.authorizedKeys.keys = with self.sshKeys; [
            GoofyDesky
            GoofyEnvy
            Droid
            MacMini
          ];
        };

        # isNormalUser alone does not create a same-named group, and agenix
        # chowns the agent key to agent:agent.
        users.groups.agent = { };

        # Key only across the tailnet. The Match block sits in extraConfig,
        # which NixOS appends after its own keys.
        services.openssh = {
          enable = true;
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            # sshd imports only listed names, so an unlisted SetEnv gets dropped.
            # Clients send COLORTERM and TERM_PROGRAM (common.nix) plus LC_PI_CLIP, the
            # name of their clipboard socket. The old WAYLAND_DISPLAY entry is gone. With
            # that variable set the pi extension returns early, and pi then runs
            # wl-paste against a socket that no longer exists.
            AcceptEnv = [
              "COLORTERM"
              "TERM_PROGRAM"
              "LC_PI_CLIP"
            ];
            # ssh -X hands the client's X server to the agent, so pi reads the
            # clipboard through xclip. NixOS derives programs.ssh.setXAuthLocation
            # from this key and points sshd at pkgs.xauth.
            X11Forwarding = true;
          };
          extraConfig = ''
            # Not a settings key in this nixpkgs. Unlink the stale .sock file that a dead
            # unix RemoteForward leaves behind, so reconnects bind again.
            StreamLocalBindUnlink yes
            Match User agent Address 100.64.0.0/10,fd7a:115c:a1e0::/48
              PubkeyAuthentication yes
              PasswordAuthentication no
              KbdInteractiveAuthentication no
              AuthenticationMethods publickey
              MaxSessions 64
          '';
        };

        # mosh UDP 60000-61000 reach the host through tailscale0, which the
        # tailscale module already trusts. No firewall ports are needed.
        programs.mosh.enable = true;

        # The kernel keeps RAPL counters root-only (CVE-2020-8694), so btop cannot
        # read CPU package watts. udev MODE only touches device nodes, never sysfs
        # attribute files, so chmod the attribute through RUN.
        services.udev.extraRules = lib.mkAfter ''
          ACTION=="add", SUBSYSTEM=="powercap", KERNEL=="intel-rapl*", TEST=="energy_uj", RUN+="${pkgs.coreutils}/bin/chmod 0444 /sys/%p/energy_uj"
        '';

        systemd.services.gufo-models = {
          description = "Fetch pinned inference weights";
          wantedBy = [ "inference.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            UMask = "0022";
          };
          path = [
            pkgs.curl
            pkgs.coreutils
          ];
          environment.SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
          script = ''
            set -eu
            export LC_ALL=C
            root=/var/lib/inference/models
            manifest=$(mktemp)
            keep=$(mktemp)
            found=$(mktemp)

            # Each manifest line is "url dest". Parallel fetch keeps the pack off
            # the boot path. The keep list drives the prune at the end.
            want() {
              printf '%s %s\n' "$1" "$2" >> "$manifest"
              printf '%s\n' "$2" >> "$keep"
            }

            # curl --create-dirs creates 0750 dirs and ignores UMask. The serve units
            # run as a DynamicUser, so mkdir plus chmod keeps every model dir 0755.
            fetch() {
              [ -s "$2" ] && exit 0
              mkdir -p "$(dirname "$2")"
              chmod 0755 "$(dirname "$2")"
              curl -fL --retry 3 --retry-all-errors -o "$2.part" "$1"
              mv "$2.part" "$2"
            }
            export -f fetch

            asr=https://huggingface.co/Qwen/Qwen3-ASR-1.7B/resolve/7278e1e70fe206f11671096ffdd38061171dd6e5
            for file in \
              chat_template.json \
              config.json \
              generation_config.json \
              merges.txt \
              model-00001-of-00002.safetensors \
              model-00002-of-00002.safetensors \
              model.safetensors.index.json \
              preprocessor_config.json \
              tokenizer_config.json \
              vocab.json
            do
              want "$asr/$file" "$root/Qwen3-ASR-1.7B/$file"
            done

            # d1 answers decision questions over text, pictures and audio. The
            # projector is optional for text, but the image path needs it.
            d1=https://huggingface.co/LiquidAI/d1-Omni-2B-GGUF/resolve/c53ae0b1f92b17065e9158d34019c9ca1ea5bcf8
            want "$d1/d1-Omni-2B-Q8_0.gguf" "$root/d1/d1-Omni-2B-Q8_0.gguf"
            want "$d1/mmproj-d1-Omni-2B-BF16.gguf" "$root/d1/mmproj-d1-Omni-2B-BF16.gguf"

            # Halogen packs. The engine needs tokenizer.json in tokenizer/ beside
            # the checkpoint, and the Signal repo ships only three tokenizer
            # files, so tokenizer.json and the merges come from peonist-ai.
            signal=https://huggingface.co/Quat3rnion/Signal-3.8-Flash-Next-HGN-v2-abliterated/resolve/d293172ad15cefcad27d4cfda829f2d2e02f3fda
            for file in \
              model.hgn \
              qwen38-flash-next-ngram.hgn \
              qwen38-flash-next-vision.hgn \
              config.json \
              preprocessor_config.json \
              video_preprocessor_config.json
            do
              want "$signal/$file" "$root/halogen-signal/$file"
            done
            for file in chat_template.jinja config.json tokenizer_config.json; do
              want "$signal/tokenizer/$file" "$root/halogen-signal/tokenizer/$file"
            done

            tok=https://huggingface.co/peonist-ai/halogen-qwen3.8-flash-next/resolve/e053f488b120b99ed2525e6ac99f68c51b3b6179
            for file in generation_config.json merges.txt tokenizer.json vocab.json; do
              want "$tok/tokenizer/$file" "$root/halogen-signal/tokenizer/$file"
            done

            # ThinkingCap abliterated: the repo ships its own complete tokenizer
            # directory, so no peonist tokenizer files are needed for this pack.
            tc=https://huggingface.co/johnlockejrr/ThinkingCap-Qwen3.8-Flash-Next-abliterated-HGN/resolve/3a79d828d1e25cd8ff29f6fab3ae5137ede6d891
            for file in \
              model.hgn \
              qwen38-flash-next-ngram.hgn \
              qwen38-flash-next-vision.hgn \
              config.json \
              preprocessor_config.json \
              video_preprocessor_config.json
            do
              want "$tc/$file" "$root/halogen-thinkingcap/$file"
            done
            for file in \
              chat_template.jinja \
              config.json \
              generation_config.json \
              merges.txt \
              tokenizer.json \
              tokenizer_config.json \
              vocab.json
            do
              want "$tc/tokenizer/$file" "$root/halogen-thinkingcap/tokenizer/$file"
            done

            # Qwen4 and ThinkingCap benchmark candidates. Each repo ships the
            # weights in two shards; the engine reads the first and resolves the
            # second beside it.
            sc117=https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-UD-GGUF/resolve/adc42b50ad912f36717a5c8836bd1922a18caac7
            for file in \
              UD-Q4_K_XL/Qwen4-35B-A3B-abliterated-UD-Q4_K_XL-00001-of-00002.gguf \
              UD-Q4_K_XL/Qwen4-35B-A3B-abliterated-UD-Q4_K_XL-00002-of-00002.gguf
            do
              want "$sc117/$file" "$root/qwen4-sc117/$file"
            done

            ossoft=https://huggingface.co/OS-Software/Qwen4-35B-A3B-Uncensored-Heretic-v2-GGUF/resolve/9453bed061d2ff6e46a0546c129c7469c18dee45
            for file in \
              Qwen4-35B-A3B-Uncensored-Heretic-v2-UD-Q4_K_XL-00001-of-00002.gguf \
              Qwen4-35B-A3B-Uncensored-Heretic-v2-UD-Q4_K_XL-00002-of-00002.gguf
            do
              want "$ossoft/$file" "$root/qwen4-ossoft/$file"
            done

            gbuzhf=https://huggingface.co/gbuzhf/Qwen4-35B-A3B-UD-Q4_K_XL-abliterated-GGUF/resolve/7b38fcd3362d0116231557ef1f68d96cf7a26366
            for file in \
              Qwen4-35B-A3B-UD-Q4_K_XL-ablit-00001-of-00002.gguf \
              Qwen4-35B-A3B-UD-Q4_K_XL-ablit-00002-of-00002.gguf
            do
              want "$gbuzhf/$file" "$root/qwen4-gbuzhf/$file"
            done

            # AD-Q4_K_M trunk plus the repo's IQ4_NL PLE shard. The bundled
            # shard 2 is Q5_0, which the loader rejects. The Compact-v2 shard 2
            # is the same table at IQ4_NL and already declares shard 2 of 2.
            atomicchat=https://huggingface.co/AtomicChat/Qwen4-35B-A3B-GGUF/resolve/main
            want "$atomicchat/Qwen4-35B-A3B-AD-Q4_K_M-00001-of-00002.gguf" \
              "$root/qwen4-atomicchat/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M-00001-of-00002.gguf"
            want "$atomicchat/Qwen4-35B-A3B-AD-Q4_K_M-Compact-v2-00002-of-00002.gguf" \
              "$root/qwen4-atomicchat/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M-00002-of-00002.gguf"

            cmod=https://huggingface.co/cmod/Qwen4-35B-A3B-Unbound-GGUF/resolve/110c8598c8b7f975b8f0cadfd2f442b7166884dd
            for file in \
              Qwen4-35B-A3B-Unbound-HQ4_K_XL-00001-of-00002.gguf \
              Qwen4-35B-A3B-Unbound-HQ4_K_XL-00002-of-00002.gguf \
              mtp-Qwen4-35B-A3B-Q8_0.gguf
            do
              want "$cmod/$file" "$root/qwen4-cmod/$file"
            done

            # Unbound v1.1, the base cmod quantized, plus the standalone 1207 MTP
            # head for the drafter pass. Two loader gates narrow the choice: trunk
            # expert tensors take only Q4_K, Q5_K, Q5_1 or Q8_0, and the PLE shard
            # only IQ4_NL, Q8_0 or BF16. Q4_K_M passes the first gate but ships a
            # Q5_0 PLE shard, so the engram IQ4_NL table stands in as shard 2.
            nokeep=https://huggingface.co/nokeepai/Qwen4-35B-A3B-Unbound-GGUF/resolve/b6b80019a76786b672a40849be036795a9ee386d
            for file in \
              Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00001-of-00002.gguf \
              MTP/mtp-Qwen4-35B-A3B-Unbound-Q8_0.gguf
            do
              want "$nokeep/$file" "$root/qwen4-nokeep/$file"
            done
            want "$nokeep/engram/Qwen4-35B-A3B-Unbound-engram-IQ4_NL.gguf_file" \
              "$root/qwen4-nokeep/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00002-of-00002.gguf"

            chips=https://huggingface.co/Kujira/Qwen4-35B-A3B-CHiPS-Abliterated-GGUF/resolve/a57812c4b19d366342cfa0ceab1ba5ecb71218ba
            for file in \
              Qwen4-35B-A3B-CHiPS-Abliterated-UD-Q4_K_XL-00001-of-00002.gguf \
              Qwen4-35B-A3B-CHiPS-Abliterated-UD-Q4_K_XL-00002-of-00002.gguf
            do
              want "$chips/$file" "$root/qwen4-chips/$file"
            done

            tcrco=https://huggingface.co/bottlecapai/ThinkingCap-Qwen3.8-Flash-Next-GGUF-RCO-3.8bpw/resolve/6b42d96bf29bc48adba6f2a721e51a5c42476067
            for file in \
              ThinkingCap-Qwen3.8-Flash-Next-RCO-3.8bpw-00001-of-00002.gguf \
              ThinkingCap-Qwen3.8-Flash-Next-RCO-3.8bpw-00002-of-00002.gguf
            do
              want "$tcrco/$file" "$root/thinkingcap-rco/$file"
            done

            # The bench trees live on this filesystem and hold the same bytes, so
            # a hardlink costs no space and no download. A dest that exists wins,
            # and the bench file is only read as the link target.
            seed() {
              if [ -f "$1" ] && [ ! -e "$2" ]; then
                mkdir -p "$(dirname "$2")"
                ln -f "$1" "$2" 2>/dev/null || true
              fi
            }
            bench=/home/agent/bench-models/halogen-packs
            while read -r src dest; do
              seed "$bench/$src" "$root/$dest"
            done <<'SEED'
signal/model.hgn halogen-signal/model.hgn
signal/qwen38-flash-next-ngram.hgn halogen-signal/qwen38-flash-next-ngram.hgn
signal/qwen38-flash-next-vision.hgn halogen-signal/qwen38-flash-next-vision.hgn
signal/config.json halogen-signal/config.json
signal/preprocessor_config.json halogen-signal/preprocessor_config.json
signal/video_preprocessor_config.json halogen-signal/video_preprocessor_config.json
signal/tokenizer/chat_template.jinja halogen-signal/tokenizer/chat_template.jinja
signal/tokenizer/config.json halogen-signal/tokenizer/config.json
signal/tokenizer/generation_config.json halogen-signal/tokenizer/generation_config.json
signal/tokenizer/merges.txt halogen-signal/tokenizer/merges.txt
signal/tokenizer/tokenizer_config.json halogen-signal/tokenizer/tokenizer_config.json
signal/tokenizer/tokenizer.json halogen-signal/tokenizer/tokenizer.json
signal/tokenizer/vocab.json halogen-signal/tokenizer/vocab.json
SEED

            # Name bash by store path. A unit PATH carries coreutils, findutils,
            # grep, sed and systemd, but not bash.
            xargs -a "$manifest" -P 4 -n 2 ${pkgs.bash}/bin/bash -c 'fetch "$0" "$1"'

            # Drop files this unit does not name. A pinned URL change leaves the
            # old build behind, and a 45 GiB shard is hard to find by hand. The
            # Q8_0 set leaves the list once the requant output exists, so this
            # reclaims 175 GiB.
            sort "$keep" > "$keep.sorted"
            if [ "$(wc -l < "$keep.sorted")" -lt 20 ]; then
              echo "keep list holds fewer than 20 files, skip prune" >&2
              exit 1
            fi
            find "$root" -type f | sort > "$found"
            comm -13 "$keep.sorted" "$found" | while read -r f; do
              echo "prune $f"
              rm -f "$f"
            done
            find "$root" -mindepth 1 -type d -empty -delete
            rm -f "$manifest" "$keep" "$keep.sorted" "$found"

            # The engram table is a standalone GGUF, so the split reader rejects
            # it as shard 2. Stamp the split keys onto a copy once per fetch.
            ple="$root/qwen4-nokeep/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00002-of-00002.gguf"
            trunk="$root/qwen4-nokeep/Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-00001-of-00002.gguf"
            if [ -s "$ple" ] && [ -s "$trunk" ] &&
              ! ${pkgs.python3}/bin/python3 ${../../scripts/patch_ple_shard.py} --check "$ple" "$trunk" >/dev/null 2>&1; then
              echo "stamp split keys onto the PLE table"
              ${pkgs.python3}/bin/python3 ${../../scripts/patch_ple_shard.py} "$ple" "$ple.patched" "$trunk"
              mv "$ple.patched" "$ple"
            fi

            chmod -R a+rX "$root"
          '';
        };

        # Each stack owns its cache and record directories. The cache subtree keys
        # on build and settings, so a shared one would only mix them.
        systemd.tmpfiles.rules = [
          "d ${halogenCacheRoot}/signal 0750 root root -"
          "d ${halogenCacheRoot}/thinkingcap 0750 root root -"
          "d ${halogenRecordRoot}/signal 0750 root root -"
          "d ${halogenRecordRoot}/thinkingcap 0750 root root -"
          # One repo, two paths. NH_OS_FLAKE and the deploy scripts keep their
          # hardcoded paths, which now resolve to the agent checkout. Remove the old
          # directories first: tmpfiles cannot replace a directory with a link.
          "L+ /root/NixConfig - - - - /home/agent/NixConfig"
        ];

        # Podman resolves a short image name only through this list. Without it,
        # every podman run or build fails with "short-name ... did not resolve".
        virtualisation.containers.registries.settings = {
          unqualified-search-registries = [
            "docker.io"
            "quay.io"
          ];
          registry = [
            { location = "docker.io"; }
            { location = "quay.io"; }
          ];
        };

        # One Halogen stack runs at a time: each maps a whole pack into graphics
        # memory, so a second start would evict the first anyway. Thinkingcap is
        # the resident main model, signal waits for an explicit start.
        virtualisation.oci-containers = {
          backend = "podman";
          containers = {
            halogen-signal = halogenContainer {
              enginePort = 8730;
              apiPort = 8731;
              modelId = "halogen-flash-next-signal-abliterated";
              checkpoint = "/models/model.hgn";
              packDir = halogenSignalPack;
              stack = "signal";
            } // {
              autoStart = false;
            };
            halogen-thinkingcap = halogenContainer {
              enginePort = 8750;
              apiPort = 8751;
              modelId = "halogen-flash-next-thinkingcap-abliterated";
              checkpoint = "/models/model.hgn";
              packDir = halogenThinkingcapPack;
              stack = "thinkingcap";
            };
          };
        };

        systemd.services.podman-halogen-signal = {
          after = [ "gufo-models.service" ];
          wants = [ "gufo-models.service" ];
          conflicts = [ "podman-halogen-thinkingcap.service" ];
        };

        systemd.services.podman-halogen-thinkingcap = {
          wantedBy = lib.mkForce [ "inference.target" ];
          after = [ "gufo-models.service" ];
          wants = [ "gufo-models.service" ];
          conflicts = [ "podman-halogen-signal.service" ];
        };

        # ADR 0001: the Collector is the only client allowed to read Halogen /metrics, so
        # one Collector runs per stack and Prometheus reads the Collector instead of the
        # engine. The stack is gated behind inference.target, so this unit only orders
        # after podman-halogen-thinkingcap and never starts it. With the engine down
        # the Collector serves history and marks the gap as an Outage.
        systemd.services.halogen-dashboard = {
          description = "Halogen dashboard Collector (thinkingcap stack)";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" "podman-halogen-thinkingcap.service" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            ExecStart = "${lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.halogen-dashboard} --halogen-url http://127.0.0.1:8751 --listen 127.0.0.1:8790 --db /var/lib/halogen-dashboard/halogen-dashboard.sqlite";
            DynamicUser = true;
            StateDirectory = "halogen-dashboard";
            Restart = "always";
            RestartSec = "5s";
            Nice = "10";
          };
        };

        # Tailnet name from the named service: halogen-dashboard.dab-octatonic.ts.net
        # (serve entries consolidated in dendritic/nixos-modules/tailscale.nix)
        dendritic.tailscaleServe.entries = [
          { service = "halogen-dashboard"; https = 443; target = "127.0.0.1:8790"; }
        ];
        dendritic.tailscaleServe.after = [ "halogen-dashboard.service" ];

        home-manager.users.${username} = self.homeConfigurations.Ramsay;
        home-manager.users.agent = self.homeConfigurations.RamsayAgent;

        # pi is the native Pi-Bolt ELF, which hardcodes the generic
        # /lib64/ld-linux-x86-64.so.2 interpreter that NixOS only provides as a stub.
        # Client TERMs (xterm-ghostty, xterm-kitty, wezterm, …) have no terminfo
        # entry in the system profile, so TUIs fail or degrade on them.
        environment.enableAllTerminfo = true;

        programs.nix-ld.enable = true;

        system.stateVersion = "26.05";
      };

    nixosModules.RamsayDisko =
      { lib, ... }:
      {
        disko.devices = {
          disk.main = {
            type = "disk";
            device = ramsayDisk;
            content = {
              type = "gpt";
              partitions = {
                boot = {
                  name = "RAMSAYBOOT";
                  size = "512M";
                  type = "EF00";
                  content = {
                    type = "filesystem";
                    format = "vfat";
                    mountpoint = "/boot";
                    mountOptions = [
                      "fmask=0077"
                      "dmask=0077"
                    ];
                  };
                };
                root = {
                  name = "RAMSAYROOT";
                  size = "100%";
                  content = {
                    type = "filesystem";
                    format = "btrfs";
                    mountpoint = "/";
                    mountOptions = [
                      "compress=zstd"
                      "noatime"
                    ];
                  };
                };
              };
            };
          };
        };
      };

    nixosModules.RamsayHardware =
      {
        config,
        lib,
        modulesPath,
        pkgs,
        ...
      }:
      {
        imports = [
          (modulesPath + "/installer/scan/not-detected.nix")
        ];

        boot.initrd.availableKernelModules = [
          "nvme"
          "xhci_pci"
          "ahci"
          "usb_storage"
          "sd_mod"
          "atlantic"
          "r8169"
        ];
        boot.initrd.kernelModules = [ ];
        # Ramsay-only kernel bump for the reset triage. Kernel 7.2.12 faulted in
        # lruvec_stat_mod_folio and hung the host, so move to 7.3. PSTORE_CONSOLE
        # saves the next oops in efivars, whose backend the kernel enables on its
        # own.
        boot.kernelPackages = pkgs.linuxPackagesFor (pkgs.linux_7_3.override {
          argsOverride = {
            structuredExtraConfig = with lib.kernel; {
              PSTORE = yes;
              PSTORE_CONSOLE = yes;
            };
          };
        });
        # GTT caps the RAM the GPU may map. 29400781 pages = 112.15 GiB of
        # 124.9 GiB, which left 12.75 GiB for the kernel and all userspace. The
        # 2026-10-30 hang peaked at 95.5 GiB mapped, so 108 GiB keeps the
        # resident model and widens the host buffer to 16.9 GiB.
        boot.kernelParams = [
          "ttm.pages_limit=28311552"
          # Without this, a lost page mapping faults instead of retrying. The
          # fault shows up as the silent engine wedge in halogen #85.
          "amdgpu.noretry=0"
          # Passthrough domain keeps device translation for the NPU driver
          # while dropping the per-map IOMMU work on the GPU path.
          "iommu=pt"
          # The 2026-11-24 oops printed "reboot is needed" and still ran 12
          # minutes until a manual power cycle. Make such faults reboot.
          "panic_on_oops=1"
          "softlockup_panic=1"
          "hardlockup_panic=1"
          "panic=10"
        ];
        # Locked weight pages cannot move, so skip compaction.
        boot.kernel.sysctl."vm.compact_unevictable_allowed" = 0;
        # The oops faulted in the page_ext path that mem alloc profiling turns
        # on. Turn it off until a kernel bump fixes mm.
        boot.kernel.sysctl."vm.mem_profiling" = "0";
        # Reset the board when the kernel wedges so deeply that even the panic
        # path cannot run.
        systemd.settings.Manager.RuntimeWatchdogSec = "1min";
        boot.kernelModules = [
          "kvm-amd"
          "atlantic"
          "r8169"
        ];
        boot.extraModulePackages = [ ];

        nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
        hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
      };
  };
}
