{ moduleWithSystem, inputs, ... }:
{
  flake.nixosModules.piRoam = moduleWithSystem (
    { self' }:
    { pkgs, ... }:
    let
      piRoam = self'.packages.piRoam;
      piRoamPlugin = ./../pi-roam-plugins/ramsaylocal;
      inherit (pkgs) coreutils;
    in
    {
      systemd.services.pi-roam = {
        description = "Pi Roam personal server";
        wantedBy = [ "multi-user.target" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        path = [ coreutils ];
        serviceConfig = {
          User = "agent";
          Group = "agent";
          WorkingDirectory = "/home/agent";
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
      # Pi Roam rejects plugin files symlinked outside its root. Install real copies.
      home-manager.users.agent.home.activation.piRoamLocalPlugin =
        inputs.home-manager.lib.hm.dag.entryAfter [ "writeBoundary" ]
          ''
            plugin_dir="$HOME/.config/pi/plugins/matt.ramsaylocal"
            rm -rf "$plugin_dir"
            mkdir -p "$plugin_dir"
            cp -R ${piRoamPlugin}/. "$plugin_dir/"
            chmod -R u+w "$plugin_dir"
          '';
    }
  );
}
