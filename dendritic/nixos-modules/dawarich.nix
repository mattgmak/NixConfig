{
  flake.nixosModules.dawarich =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.dawarich-containers;
      # Pi-hole owns host UDP 53. Use static addresses without Podman DNS.
      network = "dawarich-net";
      networkSubnet = "10.89.1.0/24";
      dbAddress = "10.89.1.10";
      redisAddress = "10.89.1.11";
    in
    {
      options.services.dawarich-containers = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Run Dawarich as rootful Podman OCI containers.";
        };
        port = lib.mkOption {
          type = lib.types.port;
          default = 3000;
          description = "Host port bound to loopback for Tailscale Serve.";
        };
        stateDirectory = lib.mkOption {
          type = lib.types.str;
          default = "/mnt/2TBSeagateHDD/dawarich";
          description = "Host directory for Dawarich data and database backups.";
        };
        publicHost = lib.mkOption {
          type = lib.types.str;
          default = "dawarich.dab-octatonic.ts.net";
          description = "Tailnet hostname used by Dawarich application hosts.";
        };
        timeZone = lib.mkOption {
          type = lib.types.str;
          default = "Asia/Hong_Kong";
          description = "Time zone passed to the Dawarich container.";
        };
      };

      config = lib.mkIf cfg.enable {
        age = {
          secrets = {
            dawarich-db-env = {
              file = ../../secrets/dawarich-db-env.age;
              mode = "0400";
            };
            dawarich-app-env = {
              file = ../../secrets/dawarich-app-env.age;
              mode = "0400";
            };
          };
        };

        systemd = {
          services = {
            dawarich-prepare = {
              description = "Prepare Dawarich state directories and Podman network";
              wantedBy = [ "multi-user.target" ];
              after = [ "mnt-2TBSeagateHDD.mount" ];
              requires = [ "mnt-2TBSeagateHDD.mount" ];
              unitConfig.RequiresMountsFor = [ "/mnt/2TBSeagateHDD" ];
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };
              path = [
                config.virtualisation.podman.package
                pkgs.coreutils
              ];
              script = ''
                set -euo pipefail
                dirs=(
                  "${cfg.stateDirectory}"
                  "${cfg.stateDirectory}/db"
                  "${cfg.stateDirectory}/shared"
                  "${cfg.stateDirectory}/public"
                  "${cfg.stateDirectory}/watched"
                  "${cfg.stateDirectory}/storage"
                  "${cfg.stateDirectory}/backups"
                )
                install -d -m 0700 -o root -g root "''${dirs[@]}"
                chmod 0700 "''${dirs[@]}"
                podman network inspect ${network} >/dev/null 2>&1 || podman network create --disable-dns --subnet=${networkSubnet} ${network}
              '';
            };

            podman-dawarich-redis = {
              after = [ "dawarich-prepare.service" ];
              requires = [ "dawarich-prepare.service" ];
            };
            podman-dawarich-db = {
              after = [ "dawarich-prepare.service" ];
              requires = [ "dawarich-prepare.service" ];
            };
            podman-dawarich-app = {
              after = [ "dawarich-prepare.service" ];
              requires = [ "dawarich-prepare.service" ];
            };

            dawarich-db-backup = {
              description = "Back up the Dawarich PostgreSQL database";
              after = [
                "podman-dawarich-db.service"
                "dawarich-prepare.service"
              ];
              requires = [
                "podman-dawarich-db.service"
                "dawarich-prepare.service"
              ];
              serviceConfig = {
                Type = "oneshot";
                User = "root";
                Group = "root";
              };
              path = [
                config.virtualisation.podman.package
                pkgs.coreutils
              ];
              script = ''
                set -euo pipefail
                umask 077
                backup_dir="${cfg.stateDirectory}/backups"
                timestamp=$(date -u +%Y%m%dT%H%M%SZ)
                tmp=$(mktemp "$backup_dir/.dawarich-db-backup.XXXXXX")
                trap 'rm -f "$tmp"' EXIT
                chmod 0600 "$tmp"
                podman exec dawarich-db pg_dump -U postgres -d dawarich_development > "$tmp"
                chmod 0600 "$tmp"
                mv "$tmp" "$backup_dir/dawarich-db-$timestamp.sql"
                trap - EXIT
              '';
            };
          };

          timers.dawarich-db-backup = {
            description = "Daily Dawarich database backup";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = "daily";
              Persistent = true;
            };
          };
        };

        virtualisation = {
          oci-containers = {
            backend = "podman";
            containers = {
              dawarich-redis = {
                image = "docker.io/redis:8-alpine";
                autoStart = true;
                cmd = [
                  "redis-server"
                  "--save"
                  "3600"
                  "1"
                  "--appendonly"
                  "no"
                ];
                volumes = [ "${cfg.stateDirectory}/shared:/data" ];
                networks = [ network ];
                extraOptions = [
                  "--ip=${redisAddress}"
                  "--health-cmd=redis-cli -e ping"
                  "--health-interval=10s"
                  "--health-timeout=10s"
                  "--health-retries=5"
                  "--health-start-period=30s"
                ];
                podman = {
                  sdnotify = "healthy";
                  user = "root";
                };
              };

              dawarich-db = {
                image = "docker.io/postgis/postgis:17-3.5-alpine";
                autoStart = true;
                extraOptions = [
                  "--ip=${dbAddress}"
                  "--shm-size=1G"
                  "--health-cmd=pg_isready -U postgres -d dawarich_development"
                  "--health-interval=10s"
                  "--health-timeout=10s"
                  "--health-retries=5"
                  "--health-start-period=30s"
                ];
                volumes = [
                  "${cfg.stateDirectory}/db:/var/lib/postgresql/data"
                  "${cfg.stateDirectory}/shared:/var/shared"
                ];
                networks = [ network ];
                environmentFiles = [ config.age.secrets.dawarich-db-env.path ];
                environment = {
                  POSTGRES_USER = "postgres";
                  POSTGRES_DB = "dawarich_development";
                };
                podman = {
                  sdnotify = "healthy";
                  user = "root";
                };
              };

              dawarich-app = {
                image = "docker.io/freikin/dawarich:1.26.2";
                autoStart = true;
                entrypoint = "web-entrypoint.sh";
                cmd = [
                  "bin/rails"
                  "server"
                  "-p"
                  "3000"
                  "-b"
                  "::"
                ];
                ports = [ "127.0.0.1:${toString cfg.port}:3000/tcp" ];
                volumes = [
                  "${cfg.stateDirectory}/public:/var/app/public"
                  "${cfg.stateDirectory}/watched:/var/app/tmp/imports/watched"
                  "${cfg.stateDirectory}/storage:/var/app/storage"
                  "${cfg.stateDirectory}/db:/dawarich_db_data"
                ];
                networks = [ network ];
                dependsOn = [
                  "dawarich-db"
                  "dawarich-redis"
                ];
                environmentFiles = [ config.age.secrets.dawarich-app-env.path ];
                environment = {
                  RAILS_ENV = "production";
                  REDIS_URL = "redis://dawarich-redis:6379";
                  DATABASE_HOST = "dawarich-db";
                  DATABASE_PORT = "5432";
                  DATABASE_USERNAME = "postgres";
                  DATABASE_NAME = "dawarich_development";
                  APPLICATION_HOSTS = "${cfg.publicHost},localhost,127.0.0.1,::1";
                  APPLICATION_PROTOCOL = "https";
                  TIME_ZONE = cfg.timeZone;
                  SELF_HOSTED = "true";
                  STORE_GEODATA = "true";
                  SIDEKIQ_EMBEDDED = "true";
                  RAILS_LOG_TO_STDOUT = "true";
                };
                extraOptions = [
                  "--add-host=dawarich-db:${dbAddress}"
                  "--add-host=dawarich-redis:${redisAddress}"
                  "--health-cmd=wget -qO - --header='X-Forwarded-Proto: https' http://127.0.0.1:3000/api/v1/health | grep -q '\"status\"\\s*:\\s*\"ok\"'"
                  "--health-interval=10s"
                  "--health-timeout=10s"
                  "--health-retries=30"
                  "--health-start-period=30s"
                  "--stop-timeout=60"
                ];
                podman = {
                  sdnotify = "healthy";
                  user = "root";
                };
              };
            };
          };
          podman.enable = true;
        };
      };
    };
}
