{
  inputs,
  self,
  withSystem,
  ...
}:
{
  flake.nixosConfigurations.minimalIso = withSystem "x86_64-linux" (
    {
      config,
      inputs',
      ...
    }:
    inputs.nixpkgs.lib.nixosSystem {
      specialArgs = {
        inherit inputs inputs';
        inherit (config) common-overlays common-nixpkgs-config;
        username = "nixos";
        hostname = self.constants.serverName;
      };
      modules = [
        inputs.home-manager.nixosModules.home-manager
        # home-modules/home.nix sets stylix.* targets. Stylix only exposes its
        # Home Manager module through home-manager.sharedModules when
        # stylix.enable is true, so the ISO needs stylixCommon too.
        self.stylixCommon
        inputs.stylix.nixosModules.stylix
        self.nixConfig
        self.nixosModules.minimalIso
        self.nixosModules.caTrust
      ];
    }
  );

  # nix build .#nixosConfigurations.minimalIso.config.system.build.isoImage
  flake.nixosModules.minimalIso =
    {
      pkgs,
      modulesPath,
      hostname,
      username,
      common-overlays,
      common-nixpkgs-config,
      ...
    }:
    {
      imports = [
        "${modulesPath}/installer/cd-dvd/installation-cd-minimal.nix"
      ];
      nixpkgs = {
        hostPlatform = "x86_64-linux";
        overlays = common-overlays;
        config = common-nixpkgs-config;
      };

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = {
          inherit
            username
            hostname
            ;
        };
        backupFileExtension = "hm-backup-1";
      };

      home-manager.users.${username} = self.homeConfigurations.minimalIso;

      environment = {
        shells = with pkgs; [
          nushell
          bash
        ];
        shellAliases = {
          # nixpkgs defaults this to `ls -alh` in /etc/bashrc, and an alias shadows
          # the lazygit shell function of the same name.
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
          fastfetch
          nitch
          zenity
          gh
          dua
          parted
          tparted
        ];
      };

      # Set your time zone.
      time.timeZone = "Asia/Hong_Kong";

      # Select internationalisation properties.
      i18n.defaultLocale = "en_HK.UTF-8";

      # Define a user account. Don't forget to set a password with 'passwd'.
      users.users.${username} = {
        isNormalUser = true;
        extraGroups = [
          "networkmanager"
          "wheel"
          "input"
          "kvm"
          "dialout"
        ];
        shell = pkgs.nushell;
        openssh.authorizedKeys.keys = with self.sshKeys; [
          GoofyDesky
          GoofyEnvy
          Droid
        ];
      };

      services.openssh.enable = true;
      security.sudo = {
        enable = true;
        wheelNeedsPassword = false;
      };
      networking.hostName = hostname;
      networking.networkmanager = {
        enable = true;
        plugins = with pkgs; [ networkmanager-openvpn ];
      };

    };

  flake.homeConfigurations.minimalIso = {
    imports = with self.homeModules; [
      nixos-home
      atuin
      zoxide
      nushell
      bash
      neovim
      starship
      yazi
      git
      direnv
      lazygit
      carapace
    ];
  };

}
