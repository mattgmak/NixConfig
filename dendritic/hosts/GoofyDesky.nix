{
  inputs,
  self,
  withSystem,
  ...
}:
{
  flake = {
    nixosConfigurations.GoofyDesky = withSystem "x86_64-linux" (
      {
        config,
        inputs',
        ...
      }:
      inputs.nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs inputs';
          inherit (config) packages common-overlays common-nixpkgs-config;
          inherit (self.constants) username;
          hostname = self.constants.desktopName;
        };
        modules = with self.nixosModules; [
          common
          ncro
          caTrust
          inputs.agenix.nixosModules.default
          copyparty-client
          GoofyDesky
          GoofyDeskyHardware
          orca-slicer
          ardour
          gamemode
          cpuTuning
          gpuTuning
          steam
          vr
          tailscale
          ai
        ];
      }
    );

    homeConfigurations.GoofyDesky = { pkgs, ... }: {
      imports = with self.homeModules; [
        nixos-home
        atuin
        zoxide
        zen-browser
        vesktop
        cs2
        nushell
        zsh
        wezterm
        neovim
        starship
        yazi
        git
        delta
        gh
        direnv
        devenv
        lazygit
        mangohud
        ghostty
        pi-coding-agent
        carapace
        bluetui
        hyprland
        stashd
        # waybar
        wlogout
        fcitx5
        mpv
        kdeconnect
        filepicker
        wiremix
        caelestia
        xdg
        udiskie
        zellij
        tmux
        worktrunk
        gh-dash
        btop
        bat
        nix-index-database
        tailscale-systray
        voxtype
        bash
        learnharness-seed
      ];
      # whisper-dictation defines no enable option. Importing it always
      # activates it, so dropping it from the imports list is the disable path.
      voxtype = {
        enable = true;
        asrBaseUrl = "https://asr.dab-octatonic.ts.net";
      };

      # pi-clip server: ssh -R localhost:7779 lands here and gets one PNG back.
      # systemd 262 has no Target= key for a socket. With Accept set it runs the
      # template named after the socket, pi-clip-serve@.service, once per
      # connection, and passes that connection in as fd 3.
      #
      # ExecStart needs bash for the >&3 redirect, and it finds the Wayland socket
      # by newest mtime because the user manager starts before Hyprland exports
      # WAYLAND_DISPLAY.
      systemd.user.sockets.pi-clip-serve = {
        Unit.Description = "pi-clip clipboard server socket";
        Socket.ListenStream = "127.0.0.1:7779";
        Socket.Accept = true;
        Install.WantedBy = [ "sockets.target" ];
      };

      systemd.user.services."pi-clip-serve@" = {
        Unit.Description = "pi-clip clipboard server for one connection";
        Service.ExecStart = "${pkgs.bash}/bin/bash -c 'export WAYLAND_DISPLAY=$(cd /run/user/$UID && ls -1t | grep -m1 ^wayland-) && exec ${pkgs.wl-clipboard}/bin/wl-paste -t image/png >&3'";
        Service.Type = "oneshot";
      };
    };

    nixosModules.GoofyDesky =
      {
        config,
        lib,
        pkgs,
        inputs,
        username,
        packages,
        common-overlays,
        common-nixpkgs-config,
        ...
      }:
      {
        age.secrets.nix-builder-key = {
          file = ../../secrets/nix-builder-goofydesky.age;
          mode = "0400";
        };

        nix.settings = {
          secret-key-files = [ config.age.secrets.nix-builder-key.path ];
          trusted-users = lib.mkAfter [
            "root"
            "goofy"
            "@wheel"
          ];
        };

        nixpkgs.overlays = common-overlays;
        nixpkgs.config = lib.mkMerge [
          common-nixpkgs-config
          {
            cudaSupport = false;
            packageOverrides =
              pkgs:
              let
                # CUDA llama-cpp: nixpkgs default is CPU-only. OpenBLAS + native CPU flags.
                # MBZUAI-IFM fork (model/K2Horizon @ 35999d1) — adds K2-Horizon arch
                # (K2-Horizon-3.7B/7B; run 3.7B at Q6_K, 512K native ctx). Merge base = b10450
                # (ece963f), so Qwen3.8 DeltaNet fix (ggml-org#27164) is preserved — fork is
                # 221 commits NEWER than b10450, not older. USE MAINLINE ggml-org/llama.cpp
                # when k2-horizon PR merges upstream: revert owner/rev/hash, recheck npmDepsHash.
                goofyCudaLlamaCpp =
                  (pkgs.llama-cpp.override {
                    cudaSupport = true;
                    rocmSupport = false;
                    metalSupport = false;
                    blasSupport = true;
                  }).overrideAttrs
                    (oldAttrs: {
                      # Version = fork's merge base (b10450); kept in lockstep with LLAMA_BUILD_NUMBER.
                      version = "10450";
                      src = pkgs.fetchFromGitHub {
                        owner = "MBZUAI-IFM";
                        repo = "llama.cpp";
                        rev = "35999d101cf2233fc54f09c3c8d599da7303ce02";
                        hash = "sha256-XQuUkBO6WbA7UiPdfv7SusIkpQNa0QCLKjzv/1qOuwc=";
                        leaveDotGit = true;
                        postFetch = ''
                          git -C "$out" rev-parse --short HEAD > $out/COMMIT
                          find "$out" -name .git -print0 | xargs -0 rm -rf
                        '';
                      };
                      npmDepsHash = "sha256-2Q7XhaLAArmviOLdQsNbYTfdyDE5pW9lR26cRHEVl9k=";
                      # nixpkgs patch 07ccce23 (PR ggml-org#30034) carries b10450 line
                      # numbers and fails on the fork's rewritten test. Re-apply its
                      # effect inline: tests read ggml_backend_dev_count() before
                      # any backend init.
                      patches = [ ];
                      postPatch = ''
                        ${oldAttrs.postPatch or ""}
                        sed -i 's/^\(    common_init();\)$/\1\n    llama_backend_init();/' tests/test-llama-archs.cpp
                        grep -q llama_backend_init tests/test-llama-archs.cpp
                      '';
                      cmakeFlags =
                        (lib.filter (f: !(lib.hasInfix "LLAMA_BUILD_NUMBER" f)) (oldAttrs.cmakeFlags or [ ]))
                        ++ [
                          (lib.cmakeFeature "LLAMA_BUILD_NUMBER" "10450")
                          "-DGGML_NATIVE=ON"
                          "-DCMAKE_CUDA_ARCHITECTURES=86" # RTX 3070 Ti — sandbox has no GPU
                        ];
                      preConfigure = ''
                        export NIX_ENFORCE_NO_NATIVE=0
                        ${oldAttrs.preConfigure or ""}
                      '';
                    });

                # PrismML fork binary: PTQ1_0 packing is not merged upstream
                # (ggml-org#29672/#29676), so goofyCudaLlamaCpp cannot load Bonsai.
                # Prebuilt CUDA 12.4 tarball, no compilation.
                llama-cpp-prism = pkgs.stdenvNoCC.mkDerivation {
                  pname = "llama-cpp-prism";
                  version = "12178";
                  src = pkgs.fetchzip {
                    url = "https://github.com/PrismML-Eng/llama.cpp/releases/download/prism-b12178-03ec600/llama-prism-b12178-03ec600-bin-linux-cuda-12.4-x64.tar.gz";
                    hash = "sha256-kVpxOr5QY/IrndMZM3qwm6yZih5yMDKYh1mExaTH9hA=";
                  };
                  # autoPatchelf reads only buildInputs and nativeBuildInputs.
                  # libcuda.so.1 comes from /run/opengl-driver at runtime.
                  nativeBuildInputs = [
                    pkgs.autoPatchelfHook
                    pkgs.patchelf
                  ];
                  buildInputs = [
                    pkgs.stdenv.cc.cc.lib
                    pkgs.openssl
                    pkgs.cudaPackages_12.cuda_cudart
                    pkgs.cudaPackages_12.libcublas
                  ];
                  autoPatchelfIgnoreMissingDeps = [ "libcuda.so.1" ];
                  dontBuild = true;
                  # Flat tarball layout: executables and shared objects share the root.
                  installPhase = ''
                    runHook preInstall
                    mkdir -p $out/bin $out/lib
                    cp -d $src/lib*.so* $out/lib/
                    cp -d $src/llama* $src/ggml-rpc-server $out/bin/
                    chmod +x $out/bin/*
                    runHook postInstall
                  '';
                  # Prepend $out/lib to the RPATH so llama-server finds the bundled libs;
                  # keep the entries autoPatchelf added.
                  postFixup = ''
                    for f in $out/bin/*; do
                      patchelf --set-rpath "$out/lib:$out/lib64:$(patchelf --print-rpath "$f")" "$f"
                    done
                    # llama.cpp loads backend plugins only from the executable directory
                    # (ggml-backend-reg.cpp:492), so mirror them next to the binaries.
                    for f in $out/lib/libggml*.so*; do
                      ln -sf "$f" "$out/bin/$(basename "$f")"
                    done
                  '';
                };
              in
              {
                llama-cpp = goofyCudaLlamaCpp;
                inherit llama-cpp-prism;

                # The fork's CMake project version is 0.3.0; whisper-cpp asks for
                # 0.6.0 when WHISPER_USE_SYSTEM_LLAMA is on.
                whisper-cpp = pkgs.whisper-cpp.override { inherit (pkgs) llama-cpp; };

                # llama-swap from GitHub releases
                llama-swap = pkgs.runCommand "llama-swap" { } ''
                  mkdir -p $out/bin
                  tar -xzf ${
                    pkgs.fetchurl {
                      url = "https://github.com/mostlygeek/llama-swap/releases/download/v211/llama-swap_211_linux_amd64.tar.gz";
                      hash = "sha256-/2KqcCz2axJlRvpjwOvKbQ1rzkp4H1ys+DTi583bRGU=";
                    }
                  } -C $out/bin
                  chmod +x $out/bin/llama-swap
                '';
              };
          }
        ];

        home-manager.users.${username} = self.homeConfigurations.GoofyDesky;
        programs.appimage = {
          enable = true;
          binfmt = true;
        };

        # copyparty on Goofeus: on-demand WebDAV via copyparty-mount (see programs.copyparty-client).
        age.secrets.copyparty-goofy-pass = {
          file = ../../secrets/copyparty-goofy-pass.age;
          owner = username;
          mode = "0400";
        };

        programs.copyparty-client = {
          enable = true;
          url = "https://copyparty.dab-octatonic.ts.net/";
          mountPoint = "/mnt/copyparty";
          passwordFile = config.age.secrets.copyparty-goofy-pass.path;
          webdavUser = "goofy";
          localUser = username;
        };

        environment.systemPackages = with pkgs; [
          immich-go
          inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.agenix
          bitwarden-desktop
          libnotify
          obsidian
          wl-clipboard
          pulseaudio-ctl
          brightnessctl
          playerctl
          bluetui
          networkmanagerapplet
          overskride
          wev
          evtest
          chromium
          xeyes
          kdePackages.okular
          qbittorrent
          gparted
          tparted
          appflowy
          qmk
          qmk-udev-rules
          qmk_hid
          via
          vial
          kbd
          prismlauncher
          hyperhdr
          google-chrome
          onedrivegui
          android-tools
          packages.osu-lazer-bin
          # Argent MCP server: pi's mcp.json spawns bare "argent", so it must be on the
          # global PATH, not just a devshell. Deduplicated from dev-shells/drpom.
          self.packages.${pkgs.stdenv.hostPlatform.system}.argent
          packages.learnharness
        ];

        boot = {
          loader = {
            grub = {
              enable = true;
              devices = [ "nodev" ];
              efiSupport = true;
              useOSProber = true;
            };
            efi.canTouchEfiVariables = true;
          };
          supportedFilesystems = [ "ntfs" ];
        };

        systemd.services.hyperhdr = {
          enable = true;
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            User = "goofy";
            Group = "dialout";
            ExecStart = "${pkgs.hyperhdr}/bin/hyperhdr";
          };
        };

        services.udev = {
          packages = with pkgs; [
            qmk
            qmk-udev-rules # the only relevant
            qmk_hid
            via
            vial
            self.packages.${pkgs.stdenv.hostPlatform.system}.finalMouseUdevRules
          ]; # packages
        }; # udev

        services.xserver.wacom.enable = true;

        services.xserver.videoDrivers = [ "nvidia" ];

        # NVIDIA gaming: max perf PowerMizer env + low-latency frame cap. VRR/G-Sync off.
        environment.sessionVariables = {
          GBM_BACKEND = "nvidia-drm";
          __GLX_VENDOR_LIBRARY_NAME = "nvidia";
          __GL_VRR_ALLOWED = "0";
          __GL_SYNC_TO_VBLANK = "0";
          __GL_MaxFramesAllowed = "1";
        };

        hardware = {
          graphics = {
            enable = true;
            enable32Bit = true;
            extraPackages = with pkgs; [
              # libglvnd ships the generic libEGL.so.1 / libGL.so.1 names.
              # Without it the GPU process dlopens nothing and runs --use-gl=disabled.
              libglvnd
              nvidia-vaapi-driver
              libva-vdpau-driver
              libvdpau
              libvdpau-va-gl
              vdpauinfo
              libva
              libva-utils
            ];
          };
          nvidia = {
            open = true;
            powerManagement.enable = true;
            modesetting.enable = true;
          };
        };
        hardware.bluetooth = {
          enable = true;
          powerOnBoot = true;
          settings = {
            General = {
              Enable = "Source,Sink,Media,Socket";
            };
          };
        };
        services.blueman.enable = true;

        # WF-1000XM6: keep A2DP transport alive when PC stream goes idle.
        # Default WirePlumber session suspend (~5s) tears down the LDAC transport;
        # resume dies with "Failure in Bluetooth audio transport" (sink node stays,
        # api.bluez5.transport empty, silence). Disable suspend for all bluez nodes
        # and cards. Node match covers pulse-native (pulse-stream) nodes too.
        services.pipewire.wireplumber.extraConfig."52-bluez-no-suspend" = {
          "monitor.bluez.rules" = [
            {
              matches = [
                {
                  "node.name" = "~bluez_.*";
                }
              ];
              actions = {
                "update-props" = {
                  "session.suspend-timeout-seconds" = 0;
                };
              };
            }
            {
              matches = [
                {
                  "device.name" = "~bluez_card.*";
                }
              ];
              actions = {
                "update-props" = {
                  "session.suspend-timeout-seconds" = 0;
                };
              };
            }
          ];
        };

        # Astro HD Camera audio interface fails to start ("set_hw_params:
        # Connection timed out") and stalls the daemon while it retries. New
        # PipeWire clients then wait on their first sync. Hide the card; the
        # HyperX SoloCast stays the default source.
        services.pipewire.wireplumber.extraConfig."50-astro-camera-off" = {
          "monitor.alsa.rules" = [
            {
              matches = [
                {
                  "device.name" = "~alsa_card.usb-QCM_Astro_HD_Camera.*";
                }
              ];
              actions = {
                "update-props" = {
                  "device.disabled" = true;
                };
              };
            }
          ];
        };

        systemd.user.services.nvidia-gaming-settings = {
          description = "NVIDIA max-performance PowerMizer";
          after = [
            "graphical-session-pre.target"
            "xdg-desktop-portal.service"
          ];
          wantedBy = [ "graphical-session.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # --no-config avoids blocking on org.freedesktop.portal.Settings when
            # portal backends are still starting; partOf was removed because that
            # blocked graphical-session.target for the full dbus timeout (~25s).
            TimeoutStartSec = 5;
            ExecStart = "${config.hardware.nvidia.package.settings}/bin/nvidia-settings --no-config -a [gpu:0]/GPUPowerMizerMode=1";
          };
        };

        systemd.oomd = {
          enable = true;
          enableUserSlices = true;

          settings.OOM = {
            SwapUsedLimit = "75%";
          };
        };

        systemd.slices.user.sliceConfig.ManagedOOMSwap = "kill";

        swapDevices = [
          {
            device = "/swapfile";
            size = 48 * 1024;
          }
        ];

        zramSwap = {
          enable = true;
          memoryPercent = 50; # 16 GiB zram on 32 GiB RAM
        };

        # Pinned to one invocation: the approval pane switches without a
        # password, and every other nh subcommand still asks. Rollback and
        # generation pruning (`nh os boot`, `nh os clean`, `nix store gc`)
        # keep the password as the safety net.
        security.sudo.extraRules = [
          {
            users = [ username ];
            commands = [
              {
                command = "/run/current-system/sw/bin/nh os switch -e none --diff never /home/goofy/NixConfig#GoofyDesky";
                options = [ "NOPASSWD" ];
              }
            ];
          }
        ];

        # Ramsay's agent key needs an entry here or tmux-bridge on Ramsay gets
        # `Permission denied (publickey)` when it ssh's back to run xdg-open.
        users.users.${username}.openssh.authorizedKeys.keys = with self.sshKeys; [
          Droid
          Ramsay
          RamsayAgentSsh
        ];

        # nixos-anywhere --target-host root@127.0.0.1 (local SSD install). Loopback only.
        users.users.root.openssh.authorizedKeys.keys = with self.sshKeys; [
          GoofyDesky
          GoofyEnvy
          Droid
        ];

        services.openssh = {
          enable = true;
          settings.PermitRootLogin = "no";
          extraConfig = ''
            Match Address 127.0.0.1,::1
              PermitRootLogin prohibit-password
          '';
        };
        # pi-clip: ssh -R maps /home/agent/.pi-clip/desky.sock on Ramsay to port
        # 7779 here, where the user socket answers with wl-paste. The
        # pi-ssh-image-clipboard extension on Ramsay reads that socket for
        # Ctrl+V. SetEnv names the client, so the zsh login hook can point
        # ~/.pi-clip/by-tty/<tty>.sock at it.
        #
        # The Wayland forward is gone. OpenSSH cannot pass the file descriptors
        # Wayland needs, so it only ever listed clipboard types. Ramsay loses
        # WAYLAND_DISPLAY, so pi's text paste stops and the extension covers
        # images only.
        #
        # NixOS 26.11 has no programs.ssh.matchBlocks, so append to common.nix's
        # extraConfig. sshd removes the forwarded socket when its connection
        # exits. The first connection stays as a shared master, so the forward
        # survives logout. ServerAliveInterval kills a master the network dropped.
        #
        # The FQDN joins the pattern because the Ghostty launcher on Desky runs
        # `ssh -t agent@ramsay.dab-octatonic.ts.net tmux ...`. ssh applies a Host
        # block only when its pattern matches the name on the command line.
        programs.ssh.extraConfig = lib.mkAfter ''
          Host ramsay ramsay.dab-octatonic.ts.net
            User agent
            RemoteForward /home/agent/.pi-clip/desky.sock localhost:7779
            SetEnv LC_PI_CLIP=desky
            ControlMaster auto
            ControlPath ~/.ssh/cm-%r@%h:%p
            ControlPersist yes
            ServerAliveInterval 30
        '';

        boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

        system.stateVersion = "24.11";

        services.cpuTuning = {
          enable = true;
          governor = "schedutil";
        };

        services.gpuTuning = {
          enable = true;
          # stock dynamic boost — no clock lock
          # max PL: 3070 Ti power-limited, give boost headroom
          powerLimit = 341;
        };

      };

    # Do not modify this module!  It was generated by ‘nixos-generate-config’
    # and may be overwritten by future invocations.  Please make changes
    # to /etc/nixos/configuration.nix instead.
    nixosModules.GoofyDeskyHardware =
      {
        config,
        lib,
        modulesPath,
        ...
      }:
      {
        imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

        boot.initrd.availableKernelModules = [
          "xhci_pci"
          "ahci"
          "nvme"
          "usbhid"
          "usb_storage"
          "sd_mod"
        ];
        boot.initrd.kernelModules = [ ];
        boot.kernelModules = [ "kvm-intel" ];
        # The host froze twice, so these parameters save a pstore record and reboot cleanly on the next hard lock.
        boot.kernelParams = [
          "nmi_watchdog=1"
          "hardlockup_panic=1"
          "softlockup_panic=1"
          "panic_on_oops=1"
          "panic=10"
        ];
        boot.extraModulePackages = [ ];

        fileSystems."/" = {
          device = "/dev/disk/by-uuid/b75e7142-2009-46cb-84f6-99cfb2b14191";
          fsType = "ext4";
        };

        fileSystems."/boot" = {
          device = "/dev/disk/by-uuid/867A-3EC6";
          fsType = "vfat";
          options = [
            "fmask=0077"
            "dmask=0077"
          ];
        };

        swapDevices = [ ];

        # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
        # (the default) this is the recommended approach. When using systemd-networkd it's
        # still possible to use this option, but it's recommended to use it in conjunction
        # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
        networking.useDHCP = lib.mkDefault true;
        # networking.interfaces.enp5s0.useDHCP = lib.mkDefault true;
        # networking.interfaces.wlo1.useDHCP = lib.mkDefault true;

        nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
        hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
      };

  };
}
