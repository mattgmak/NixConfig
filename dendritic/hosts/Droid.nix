{ self, inputs, ... }:
{
  # Apps: mv.unstable (aarch64-linux). Proot/bootstrap: nix-on-droid release-24.05 + nixpkgs 24.05 (flake nixpkgs-droid).
  # activationPackage eval: --impure (upstream #545 hardcoded proot store paths). Host may need that proot path in store.
  flake.nixOnDroidConfiguration =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Stylix's home-manager integration reads osConfig (see stylix/home-manager-integration.nix).
      # Nix-on-droid does not pass it like NixOS does; without this, HM infers osConfig lazily and hits infinite recursion.
      hmSpecialArgs = {
        inherit (self.constants) username;
        hostname = "Droid";
        osConfig = config;
      };
      # C-; sends the kitty keyboard protocol encoding of Ctrl+; (ESC [ 59 ; 5 u).
      termuxProperties = pkgs.writeText "termux.properties" (
        lib.generators.toKeyValue { } {
          extra-keys = "[['ESC','/','-','HOME','UP','END','PGUP',{'macro':'ESC [ 5 9 ; 5 u','display':'C-;'}],['TAB','CTRL','ALT','LEFT','DOWN','RIGHT','PGDN','DRAWER','KEYBOARD']]";
        }
      );
      # Nerd font from the mv overlay, used by terminal.font and installed as ~/.termux/font.ttf.
      fontTtf = "${pkgs.nerd-fonts.iosevka-term}/share/fonts/truetype/NerdFonts/IosevkaTerm/IosevkaTermNerdFont-Regular.ttf";
      # One command into the tmux session "agents" on Ramsay. mosh keeps the
      # link across a network switch; ssh -4 -t is the fallback when mosh is absent.
      # Rename this attribute and the shellAliases entry together.
      ramsay = pkgs.writeShellScriptBin "ramsay" ''
        set -eu
        # Ramsay tailnet IPv4. MagicDNS can answer AAAA on some networks and the
        # v6 path fails there, so every transport forces IPv4. The host key for
        # this address is the same key as ramsay.dab-octatonic.ts.net.
        host="agent@100.76.193.66"
        session="agents"
        opts="-4 -p 22 -o PreferredAuthentications=publickey -o PasswordAuthentication=no"
        case "''${TERM:-}" in
          "" | dumb | unknown) export TERM=xterm-256color ;;
        esac
        if command -v mosh >/dev/null 2>&1; then
          exec mosh --ssh="ssh $opts" "$host" -- tmux new-session -A -s "$session"
        fi
        exec ssh -t $opts "$host" "TERM=xterm-256color tmux new-session -A -s $session"
      '';
    in
    {
      imports = [
        inputs.stylix.nixOnDroidModules.stylix
        # Same palette/fonts as other hosts; stylix requires image or base16Scheme on both droid and HM.
        self.stylixCommon
      ];

      stylix = {
        overlays.enable = lib.mkForce false;
        enable = lib.mkForce true;
      };

      environment.packages = with pkgs; [
        procps
        killall
        diffutils
        findutils
        util-linux
        tzdata
        hostname
        man
        gnugrep
        gnupg
        gnused
        gnutar
        bzip2
        gzip
        xz
        zip
        unzip
        which
        openssh
        mosh
        tmux
        ramsay
        cowsay
        curlMinimal
        busybox
        dnsutils
      ];

      home-manager.config = {
        programs = {
          zsh = {
            shellAliases = {
              # The name is "ramsay": rename it here and in the wrapper above.
              ramsay = "${ramsay}/bin/ramsay";
            };
            # Root-owned store dirs in fpath fail compaudit under the non-root
            # Termux/proot uid and the [y/n] check aborts completions on every
            # new shell; -u skips the audit (nix store is still read-only).
            completionInit = "autoload -U compinit && compinit -u";
          };
          ssh = {
            enable = true;
            enableDefaultConfig = false;
          };
        };
        imports = with self.homeModules; [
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
          carapace
          tmux
          nix-index-database
          # pi-coding-agent off until signed remote builders verified on device
          # pi-coding-agent
        ];
        stylix = {
          targets = {
            gnome = {
              # Stylix enables gnome/gtk/kde on Linux by default; those use dconf and fail HM activation on Termux (no session dbus).
              enable = lib.mkForce false;
            };
            gtk = {
              enable = lib.mkForce false;
            };
            kde = {
              enable = lib.mkForce false;
            };
            rofi = {
              # Rofi is not installed; Stylix still writes the renamed programs.rofi.font option.
              enable = false;
            };
          };
        };
        # HM defaults dconf on for Linux; dbus is not available in this environment.
        dconf.enable = false;
        age = {
          # agenix's HM module only decrypts from a systemd user service, which does
          # not exist on Android, and it keeps secrets in XDG_RUNTIME_DIR, which
          # Android leaves unset (all reads would hit /agenix). Keep them under
          # $HOME instead; the activation step lives in zsh.nix.
          secretsDir = lib.mkForce "\${HOME}/.local/state/agenix";
          secretsMountPoint = lib.mkForce "\${HOME}/.local/state/agenix.d";
          identityPaths = [ "/data/data/com.termux.nix/files/home/.ssh/id_ed25519" ];
        };
        # Termux extra-keys: KEYBOARD (toggles the soft keyboard) ends row 2; a C-; macro
        # button ends row 1. Termux maps Ctrl only to letters and [ ] ^ _ /, so the CTRL
        # modifier alone drops ';' (no legacy encoding); the button sends kitty CSI-u bytes.
        # nix-on-droid has no option for termux.properties, so manage it via home.file.
        # The app runs outside proot and reads real files only (store symlinks are invisible
        # there, docs/droid-handbook.md pitfall 9), so termuxRealFiles copies the file.
        # lib.hm is home-manager's lib; the outer lib here is nixpkgs'. Pass the dag
        # entry attrs directly. hm.dag.isEntry requires data, after, AND before; a
        # missing field makes HM wrap the whole attrs as the entry's data string.
        # font.ttf needs the same real-file treatment: the app runs outside proot
        # and cannot read a store symlink.
        home = {
          file = {
            ".termux/termux.properties" = {
              source = termuxProperties;
            };
          };
          stateVersion = "24.05";
          activation = {
            termuxRealFiles = {
              after = [ "writeBoundary" ];
              before = [ ];
              data = ''
                mkdir -p "$HOME/.termux"
                rm -f "$HOME/.termux/termux.properties"
                cp "${termuxProperties}" "$HOME/.termux/termux.properties"
                chmod u+w "$HOME/.termux/termux.properties"
                rm -f "$HOME/.termux/font.ttf"
                cp "${fontTtf}" "$HOME/.termux/font.ttf"
                chmod u+w "$HOME/.termux/font.ttf"
              '';
            };
          };
        };
      };

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = hmSpecialArgs;
        backupFileExtension = "hm-backup-1";
      };

      user = {
        # user.userName = self.constants.username;
        # user.shell = "${pkgs.nushell}/bin/nu";
        shell = "${pkgs.zsh}/bin/zsh";
        # The module default reads `id -u` on the build host (1000). Proot runs as
        # the Android app uid, so ssh aborts pre-auth on the missing entry.
        uid = 10468;
        gid = 10468;
      };

      # Backup etc files instead of failing to activate generation if a file already exists in /etc
      environment.etcBackupExtension = ".bak";

      environment.etc."ssh/sshd_config".source = pkgs.writeText "droid-sshd-config" ''
        Port 8022
        HostKey /etc/ssh/ssh_host_ed25519_key
        PermitRootLogin yes
        PasswordAuthentication no
        UsePAM no
      '';

      # Read the changelog before changing this value
      system.stateVersion = "24.05";

      # MagicDNS answers AAAA for the ts.net names and the v6 path fails from the
      # phone, so pin Ramsay to its tailnet IPv4 for ssh and HTTP alike.
      networking.extraHosts = ''
        100.76.193.66 ramsay.dab-octatonic.ts.net ramsay
      '';

      # Flakes only. The old "getting pseudoterminal attributes: Permission denied"
      # failure came from the proot TCGETS2 bug, fixed upstream, not from the
      # builders line. builders-use-substitutes pulls outputs from the cache
      # instead of copying them back over ssh.
      nix.extraOptions = ''
        experimental-features = nix-command flakes
        builders-use-substitutes = true
        builders = ssh-ng://root@ramsay.dab-octatonic.ts.net aarch64-linux - 5 1 - - AAAAC3NzaC1lZDI1NTE5AAAAII1zk63+hPq2dUA/6MUgLW3ryisp/dZQ8GuiPDYpyiFK
      '';
      nix = {
        substituters = [
          "https://cache.nixos.org"
          "http://ramsay.dab-octatonic.ts.net:5000"
          "https://nix-on-droid.cachix.org"
          "https://nix-community.cachix.org"
          "https://yazi.cachix.org"
        ];
        trustedPublicKeys = [
          "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "nix-on-droid.cachix.org-1:56snoMJTXmDRC1Ei24CmKoUqvHJ9XCp+nidK7qkMQrU="
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          "yazi.cachix.org-1:Dcdz63NZKfvUCbDGngQDAZq6kOroIrFoyO064uvLh8k="
        ]
        ++ self.builderPublicKeys;
      };

      terminal.font = lib.mkForce fontTtf;
      # Set your time zone
      time.timeZone = "Asia/Hong_Kong";
    };
}
