{
  inputs,
  self,
  moduleWithSystem,
  ...
}:
{
  flake.nixosModules.common = moduleWithSystem (
    perSystem@{ self' }:
    {
      lib,
      pkgs,
      hostname,
      username,
      ...
    }:
    let
      mv = perSystem.self'.legacyPackages.mv;
    in
    {
      imports = [
        self.fonts
        self.stylixCommon
        self.stylixLinux
        self.stylixCursor
        inputs.home-manager.nixosModules.home-manager
        inputs.stylix.nixosModules.stylix
        self.nixConfig
        self.nixosModules.syncthing
        self.nixosModules.authNotify
      ];
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = {
          inherit
            hostname
            username
            mv
            ;
        };
        backupFileExtension = "hm-backup-1";
        sharedModules = [
          (
            { lib, ... }:
            {
              # Stylix KDE target sets XDG_CONFIG_DIRS with unexpanded shell syntax
              # (${XDG_CONFIG_DIRS:+:...}). Apps that split on ':' (e.g. Neovim) then
              # hit E79 errors and can SIGABRT. We use Hyprland, not Plasma.
              stylix.targets.kde.enable = lib.mkForce false;
              # HM 26.11 requires explicit pointerCursor enable (stylix sets the
              # rest of the attrs via stylix.cursor, so this only satisfies the
              # new option contract — no behavior change).
              home.pointerCursor.enable = true;
            }
          )
        ];
      };

      # Enable networking
      networking.hostName = hostname;
      networking.networkmanager = {
        enable = true;
        plugins = with pkgs; [ networkmanager-openvpn ];
      };
      networking.firewall = {
        enable = true;
        allowedTCPPorts = [
          80
          443
          8181
        ];
        allowedUDPPorts = [
          80
          443
          3210
        ];
        allowedTCPPortRanges = [
          # KDEConnect
          {
            from = 1714;
            to = 1764;
          }
          # Dev work
          {
            from = 3000;
            to = 3003;
          }
          {
            from = 8081;
            to = 8084;
          }
          {
            from = 3210;
            to = 3213;
          }
        ];
        allowedUDPPortRanges = [
          # KDEConnect
          {
            from = 1714;
            to = 1764;
          }
        ];
      };
      environment = {
        sessionVariables = {
          NH_OS_FLAKE = "/home/${username}/NixConfig";
          TERMINAL = "ghostty";
          BROWSER = "zen-beta";
          GTK_USE_PORTAL = "1";
          # Disaabled for obsidian because no stylus support
          # NIXOS_OZONE_WL = "1";
        };
        shells = with pkgs; [
          nushell
          zsh
          bash
        ];
        # nixpkgs defaults this to `ls -alh` in /etc/zshrc, and an alias
        # shadows the lazygit shell function of the same name.
        shellAliases.l = null;
        systemPackages = with pkgs; [
          wget
          chezmoi
          appimage-run
          fzf
          ripgrep
          zip
          unzip
          nixfmt
          nixd
          kitty
          nh
          nvd
          nix-output-monitor
          fastfetch
          nitch
          nix-prefetch-github
          nvfetcher
          zenity
          base16-shell-preview
          nurl
          dua
          nautilus
          kdePackages.dolphin
          git-credential-manager
          kdePackages.kdeconnect-kde
          lazyjournal
          stylua
          shfmt
          shellcheck
          inputs.wiremix.packages.${pkgs.stdenv.hostPlatform.system}.wiremix
          ffmpeg-full
          uwsm
          kdePackages.kdeconnect-kde
          qimgv
          pdfarranger
          paprefs
          pulseaudio-ctl
          croc
          devbox
          go_1_27
          podman-tui
          jq
          dnsutils
          systemctl-tui
          vesktop
          inputs.codegraph.packages.${pkgs.stdenv.hostPlatform.system}.default
          pciutils
          pkgconf
          # Hyprland plugins resolve hook symbols by parsing `nm -D` output on
          # /proc/self/exe. The cap wrapper below skips the package's PATH wrapper.
          binutils
        ];
      };

      programs.gpu-screen-recorder.enable = true;

      services.gvfs.enable = true;
      services.udisks2.enable = true;

      programs.dconf.enable = true;

      programs.hyprland = {
        enable = true;
        withUWSM = true;
        package = pkgs.hyprland;
        portalPackage = pkgs.xdg-desktop-portal-hyprland;
      };

      # The package wraps bin/Hyprland with wrapProgram, so the cap_sys_nice
      # wrapper fails the wrapper ELF check. Point it at the real binary.
      # That also drops the wrapped PATH, hence binutils above.
      # Drop this when the package uses makeBinaryWrapper (nixpkgs #573247).
      security.wrappers.Hyprland.source = lib.mkForce "${pkgs.hyprland}/bin/.Hyprland-wrapped";

      # termfilepickers portal is installed via home-manager, but NIX_XDG_DESKTOP_PORTAL_DIR
      # restricts backend discovery to the system closure. Add it here so its .portal file
      # lands in the system portal dir, allowing xdg-desktop-portal to route FileChooser to it.
      xdg.portal.extraPortals = lib.mkAfter [
        inputs.xdg-termfilepickers.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];

      programs.nix-ld = {
        enable = true;
        # libraries = with pkgs; [ ];
      };

      # sshd only forwards the variables its AcceptEnv lists; without these the
      # remote side loses COLORTERM and TUIs drop to 256 colors.
      programs.ssh.extraConfig = "SendEnv COLORTERM TERM_PROGRAM";

      virtualisation.podman = {
        enable = true;
        dockerCompat = true;
        defaultNetwork.settings.dns_enabled = true; # Required for containers under podman-compose to be able to talk to each other.
      };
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
      programs.zsh.enable = true;

      # Define a user account. Don't forget to set a password with 'passwd'.
      users.users.${username} = {
        isNormalUser = true;
        description = "Goofy";
        extraGroups = [
          "networkmanager"
          "wheel"
          "adbusers"
          "input"
          "kvm"
          "dialout"
          "docker"
          "podman"
        ];
        shell = pkgs.zsh;
      };

      # Add flatpak support
      services.flatpak.enable = true;
    }
  );
}
