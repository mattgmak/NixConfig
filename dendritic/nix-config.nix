{ self, ... }: {
  flake.nixConfig =
    { pkgs, ... }:
    {
      nix = {
        settings = {
          substituters = [
            "https://cache.nixos.org"
            # Ramsay's nix-serve-ng cache, signed with the ramsay builder key.
            "http://ramsay.dab-octatonic.ts.net:5000"
            # Only source for the cross-built proot-static paths nix-on-droid
            # release-24.05 hardcodes (upstream #545): Droid eval needs them.
            "https://nix-on-droid.cachix.org"
            "https://hyprland.cachix.org"
            "https://nix-community.cachix.org"
            "https://nix-gaming.cachix.org"
            "https://yazi.cachix.org"
            "https://cache.nixos-cuda.org"
            "https://gufo.cachix.org"
          ];
          trusted-public-keys = [
            "nix-on-droid.cachix.org-1:56snoMJTXmDRC1Ei24CmKoUqvHJ9XCp+nidK7qkMQrU="
            "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
            "nix-gaming.cachix.org-1:nbjlureqMbRAxR1gJ/f3hxemL9svXaZF/Ees8vCUUs4="
            "yazi.cachix.org-1:Dcdz63NZKfvUCbDGngQDAZq6kOroIrFoyO064uvLh8k="
            "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
            "gufo.cachix.org-1:rfZe3n4lHINgyoACKzs5EthIZmBNvEyCCtufUpth0PE="
          ]
          ++ self.builderPublicKeys;
          warn-dirty = false;
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          # nix-direnv roots the shell closure alone. Unrooted flake sources and
          # build-time deps die at GC, then a reload re-downloads every input.
          # Ramsay and the desktop hosts use direnv devshells heavily, so the
          # blanket keep stays on. Headless hosts that re-fetch everything from
          # cache.nixos + the ramsay binary cache override with
          # `lib.mkForce false` (Goofeus does). The flake-gc module re-roots
          # active flake sources, so a per-host drop of the blanket keep is safe.
          keep-outputs = true;
          keep-derivations = true;
          # Hardlink dedup of store duplicates; keeps the store small between GCs.
          auto-optimise-store = true;
        };
        gc = {
          options = "--delete-older-than 3d";
        }
        // (
          if pkgs.stdenv.hostPlatform.isDarwin then
            {
              interval = {
                Hour = 8;
              };
            }
          else
            {
              automatic = true;
              dates = "daily";
            }
        );
      };

    };
}
