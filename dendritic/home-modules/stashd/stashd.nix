{ self, ... }:
{
  flake.homeModules.stashd =
    { pkgs, ... }:
    let
      package = self.packages.${pkgs.stdenv.hostPlatform.system}.stashd;
    in
    {
      home.packages = [ package ];

      systemd.user.services.stashd = {
        Unit = {
          Description = "Stashd clipboard history";
          PartOf = "graphical-session.target";
          After = "graphical-session.target";
        };
        Service = {
          ExecStart = "${package}/bin/stashd daemon";
          Restart = "on-failure";
          RestartSec = 2;
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };
    };
}
