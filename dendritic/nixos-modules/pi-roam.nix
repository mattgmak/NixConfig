{ moduleWithSystem, ... }:
{
  flake.nixosModules.piRoam = moduleWithSystem (
    { self' }:
    { pkgs, ... }:
    let
      piRoam = self'.packages.piRoam;
      inherit (pkgs) coreutils;
    in
    {
      systemd.services.pi-roam = {
        description = "Pi Roam personal server";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          User = "agent";
          Group = "agent";
          WorkingDirectory = "/home/agent";
          Path = [ coreutils ];
          ExecStart = "${piRoam}/bin/pi-roam server --host 127.0.0.1 --port 8799 --public-host pi-roam.dab-octatonic.ts.net";
          Environment = [
            "HOME=/home/agent"
            "XDG_CONFIG_HOME=/home/agent/.config"
            "XDG_DATA_HOME=/home/agent/.local/share"
            "XDG_STATE_HOME=/home/agent/.local/state"
            "XDG_CACHE_HOME=/home/agent/.cache"
          ];
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
      home-manager.users.agent.home.file.".config/pi/plugins/matt.ramsaylocal" = {
        source = ./../pi-roam-plugins/ramsaylocal;
        recursive = true;
      };
    }
  );
}
