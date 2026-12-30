{ inputs, self, ... }:
{
  flake.nixosModules.ncro =
    { lib, hostname, ... }:
    {
      imports = [ inputs.ncro.nixosModules.default ];

      services.ncro = {
        enable = true;
        port = 8080;
        openFirewall = false;
        settings = {
          server.listen = "localhost:8080";
          upstreams = [
            {
              url = "https://cache.nixos.org";
              priority = 10;
              public_key = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
            }
            {
              url =
                if hostname == self.constants.ramsayName then
                  "http://127.0.0.1:5000"
                else
                  "http://ramsay.dab-octatonic.ts.net:5000";
              priority = 20;
              public_key = self.builderSites.ramsay.nixPublicKey;
            }
            {
              url = "https://nix-on-droid.cachix.org";
              priority = 30;
              public_key = "nix-on-droid.cachix.org-1:56snoMJTXmDRC1Ei24CmKoUqvHJ9XCp+nidK7qkMQrU=";
            }
            {
              url = "https://hyprland.cachix.org";
              priority = 40;
              public_key = "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=";
            }
            {
              url = "https://nix-community.cachix.org";
              priority = 50;
              public_key = "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=";
            }
            {
              url = "https://nix-gaming.cachix.org";
              priority = 60;
              public_key = "nix-gaming.cachix.org-1:nbjlureqMbRAxR1gJ/f3hxemL9svXaZF/Ees8vCUUs4=";
            }
            {
              url = "https://yazi.cachix.org";
              priority = 70;
              public_key = "yazi.cachix.org-1:Dcdz63NZKfvUCbDGngQDAZq6kOroIrFoyO064uvLh8k=";
            }
            {
              url = "https://cache.nixos-cuda.org";
              priority = 80;
              public_key = "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M=";
            }
            {
              url = "https://gufo.cachix.org";
              priority = 90;
              public_key = "gufo.cachix.org-1:rfZe3n4lHINgyoACKzs5EthIZmBNvEyCCtufUpth0PE=";
            }
          ];
        };
      };
      nix.settings.substituters = lib.mkForce [ "http://localhost:8080" ];
      nix.settings.narinfo-cache-positive-ttl = 0;
    };
}
