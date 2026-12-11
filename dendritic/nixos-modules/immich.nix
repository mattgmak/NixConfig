{ moduleWithSystem, ... }:
{
  flake.nixosModules.immich = moduleWithSystem (
    perSystem@{ self' }:
    {
      pkgs,
      ...
    }:
    let
      mv = perSystem.self'.legacyPackages.mv;
    in
    {
      services.immich = {
        enable = true;
        host = "0.0.0.0";
        mediaLocation = "/mnt/2TBSeagateHDD/immich";
        package = mv.homelab.immich;
        # The ML service runs on Ramsay; see nixos-modules/immich-ml.nix.
        machine-learning.enable = false;
        settings.machineLearning.url = "http://ramsay.dab-octatonic.ts.net:3003";
      };

      # nixpkgs (26.11) hardcodes IMMICH_MACHINE_LEARNING_URL=http://localhost:3003
      # in the unit env, and the unit env beats IMMICH_CONFIG_FILE. systemd
      # applies Environment= in order, last wins, so mkAfter appends the
      # correct URL after nixpkgs' localhost entry.
      systemd.services.immich-server.serviceConfig.Environment = pkgs.lib.mkAfter [
        "IMMICH_MACHINE_LEARNING_URL=http://ramsay.dab-octatonic.ts.net:3003"
      ];

      systemd.services.immich-media-dir = {
        description = "Ensure immich owns its media directory on the HDD";
        serviceConfig.Type = "oneshot";
        path = [ pkgs.util-linux ];
        wantedBy = [ "immich-server.service" ];
        before = [ "immich-server.service" ];
        after = [ "mnt-2TBSeagateHDD.mount" ];
        script = ''
          if mountpoint -q /mnt/2TBSeagateHDD; then
            mkdir -p /mnt/2TBSeagateHDD/immich
            chown immich:immich /mnt/2TBSeagateHDD/immich
            chmod 2770 /mnt/2TBSeagateHDD/immich
          fi
        '';
      };
    }
  );
}
