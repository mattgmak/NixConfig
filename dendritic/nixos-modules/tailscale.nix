{
  flake.nixosModules.tailscale =
    {
      config,
      hostname,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.dendritic.tailscaleServe;
    in
    {
      options.dendritic.tailscaleServe = {
        entries = lib.mkOption {
          type = lib.types.listOf (
            lib.types.submodule {
              options = {
                service = lib.mkOption { type = lib.types.str; };
                https = lib.mkOption {
                  type = lib.types.nullOr lib.types.port;
                  default = null;
                };
                http = lib.mkOption {
                  type = lib.types.nullOr lib.types.port;
                  default = null;
                };
                target = lib.mkOption { type = lib.types.str; };
              };
            }
          );
          default = [ ];
        };
        after = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        };
        preScript = lib.mkOption {
          type = lib.types.lines;
          default = "";
        };
      };

      config = {
        services.tailscale = {
          enable = true;
          useRoutingFeatures = "client";
          # Goofeus is the tailnet DNS server — don't accept pushed DNS (loop risk).
          extraSetFlags = if hostname == "Goofeus" then [ "--accept-dns=false" ] else [ "--accept-dns=true" ];
          extraUpFlags = lib.optionals (hostname != "Goofeus") [ "--exit-node-allow-lan-access" ];
        };

        networking.nftables.enable = true;
        networking.firewall = {
          enable = true;
          # Always allow traffic from your Tailscale network
          trustedInterfaces = [ "tailscale0" ];
          # Allow the Tailscale UDP port through the firewall
          allowedUDPPorts = [ config.services.tailscale.port ];
        };

        # 2. Force tailscaled to use nftables (Critical for clean nftables-only systems)
        # This avoids the "iptables-compat" translation layer issues.
        systemd.services.tailscaled.serviceConfig.Environment = [
          "TS_DEBUG_FIREWALL_MODE=nftables"
        ];

        # 3. Optimization: Prevent systemd from waiting for network online
        # (Optional but recommended for faster boot with VPNs)
        systemd.network.wait-online.enable = false;
        boot.initrd.systemd.network.wait-online.enable = false;

        # One oneshot applies every entry serially: concurrent `tailscale serve`
        # invocations read-modify-write the same node config and clobber each other.
        systemd.services.tailscale-serve-all = lib.mkIf (cfg.entries != [ ]) {
          description = "Tailscale serve (consolidated)";
          after = [ "tailscaled.service" ] ++ cfg.after;
          wants = [ "tailscaled.service" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          path = [
            config.services.tailscale.package
            pkgs.coreutils
            pkgs.jq
          ];
          script = ''
            for _ in $(seq 1 30); do
              if tailscale status &>/dev/null; then
                break
              fi
              sleep 2
            done

            ${cfg.preScript}

            ${lib.concatMapStrings (
              e:
              let
                port = if e.https != null then "--https=${toString e.https}" else "--http=${toString e.http}";
              in
              ''
                # serve config writes race on etag; retry a few times
                for _ in $(seq 1 10); do
                  tailscale serve --yes --service=svc:${e.service} ${port} ${e.target} && break
                  sleep 1
                done
              ''
            ) cfg.entries}
          '';
        };
      };
    };
}
