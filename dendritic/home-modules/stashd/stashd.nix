{ self, ... }:
{
  flake.homeModules.stashd =
    { pkgs, config, lib, ... }:
    let
      package = self.packages.${pkgs.stdenv.hostPlatform.system}.stashd;
    in
    {
      home.packages = [ package ];

      # The setting must stay editable from the Settings window, so write it through
      # an activation merge instead of a read-only store symlink.
      home.activation.stashdDecorations = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        cfg="${config.xdg.configHome}/stashd/settings.json"
        mkdir -p "$(dirname "$cfg")"
        [ -s "$cfg" ] || echo '{}' > "$cfg"
        ${pkgs.jq}/bin/jq '.compositor_decorations = true' "$cfg" > "$cfg.tmp"
        mv "$cfg.tmp" "$cfg"
      '';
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
