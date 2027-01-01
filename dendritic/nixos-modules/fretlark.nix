{
  flake.nixosModules.fretlark =
    { pkgs, packages, ... }:
    let
      image = packages.fretlark-image;
    in
    {
      systemd.tmpfiles.rules = [
        "d /var/lib/fretlark 0750 root root -"
      ];

      systemd.services.fretlark-image-build = {
        description = "Build Fretlark OCI image";
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          StateDirectory = "fretlark-image-build";
        };
        wantedBy = [ "podman-fretlark.service" ];
        before = [ "podman-fretlark.service" ];
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        path = [ pkgs.podman ];
        script = "${image}/bin/fretlark-image-build";
      };

      virtualisation.oci-containers.containers.fretlark = {
        image = image.passthru.fullName;
        autoStart = true;
        ports = [ "127.0.0.1:8877:8877/tcp" ];
        volumes = [ "/var/lib/fretlark:/data:rw" ];
        environment = {
          PORT = "8877";
          PERSIST_TO = "/data";
          STORAGE_LIMIT_MB = "0";
        };
        podman.sdnotify = "conmon";
      };

      dendritic.tailscaleServe.entries = [
        {
          service = "fretlark";
          https = 443;
          target = "127.0.0.1:8877";
        }
      ];
      dendritic.tailscaleServe.after = [ "podman-fretlark.service" ];
    };
}
