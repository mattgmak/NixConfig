{ moduleWithSystem, ... }:
{
  flake.nixosModules.immich-ml = moduleWithSystem (
    perSystem@{ self' }:
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      mlPkg = perSystem.self'.legacyPackages.mv.homelab.immich.machine-learning;
      cfg = config.services.immich-ml;
    in
    {
      options.services.immich-ml = {
        enable = lib.mkEnableOption "Immich machine learning";
        statePath = lib.mkOption {
          type = lib.types.str;
          default = "/var/lib/immich-ml";
        };
        port = lib.mkOption {
          type = lib.types.port;
          default = 3003;
        };
      };

      config = lib.mkIf cfg.enable {
        systemd.services.immich-ml = {
          description = "Immich machine learning (standalone)";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          # NixOS mounts / ro and ProtectSystem=strict keeps it ro inside the
          # unit. hf_hub/xet default to $HOME/.cache (= / here), so point
          # every cache at the StateDirectory, which chowns it to the
          # dynamic user.
          environment = {
            HOME = cfg.statePath;
            HF_HOME = cfg.statePath;
            HF_XET_CACHE = "${cfg.statePath}/xxet";
            MACHINE_LEARNING_CACHE_FOLDER = cfg.statePath;
          };
          serviceConfig = {
            Type = "simple";
            ExecStart = "${mlPkg}/bin/machine-learning";
            DynamicUser = true;
            StateDirectory = "immich-ml";
            ReadWritePaths = [ cfg.statePath ];
            Restart = "on-failure";
            RestartSec = 3;
          };
        };

        networking.firewall.interfaces."tailscale0".allowedTCPPorts = [ cfg.port ];
      };
    }
  );
}
