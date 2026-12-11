# Ramsay's restic backup to B2 bucket RamsayBackup, mirroring restic-goofeus.nix.
{
  flake.nixosModules.resticRamsay =
    { config, ... }:
    {
      age.secrets = {
        restic-password = {
          file = ../../secrets/restic-password.age;
          mode = "0400";
        };
        restic-b2-ramsay-env = {
          file = ../../secrets/restic-b2-ramsay-env.age;
          mode = "0400";
        };
      };

      services.restic.backups.ramsay = {
        initialize = true;
        user = "root";
        passwordFile = config.age.secrets.restic-password.path;
        environmentFile = config.age.secrets.restic-b2-ramsay-env.path;
        repository = "s3:https://s3.eu-central-003.backblazeb2.com/RamsayBackup/";
        createWrapper = true;
        extraOptions = [ "s3.region=eu-central-003" ];
        paths = [
          "/home/agent/hermes/.hermes"
          "/home/agent/.pi"
          "/home/agent/.config/syncthing"
          "/var/lib/hermes-alt"
          "/var/lib/tailscale"
          # Hindsight PG data volumes (banks hermes-main and hermes-alt).
          "/var/lib/containers/storage/volumes/hindsight-data/_data"
          "/var/lib/containers/storage/volumes/hindsight-alt-data/_data"
        ];
        exclude = [
          "/home/agent/hermes/.hermes/cache"
          "/home/agent/hermes/.hermes/bot-desktop"
          "/home/agent/.pi/cache"
          "/home/agent/.pi/logs"
          "/home/agent/Music"
          "/nix/store"
          "/var/lib/inference"
        ];
        extraBackupArgs = [ "--one-file-system" ];
        timerConfig = {
          OnCalendar = "daily";
          RandomizedDelaySec = "1h";
          Persistent = true;
        };
        pruneOpts = [
          "--keep-daily 7"
          "--keep-weekly 4"
          "--keep-monthly 6"
        ];
      };
    };
}
