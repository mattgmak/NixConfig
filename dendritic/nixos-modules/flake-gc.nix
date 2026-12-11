# GC support for hosts with keep-outputs/keep-derivations forced off. Two
# failure modes it addresses:
#   1. nix-direnv profiles accumulate one per devshell hash and are never
#      collected, so the store ratchets up. Prune entries older than 30 days.
#   2. Flake source trees are neither derivations nor gcroots, so GC deletes
#      them and the next eval re-copies gigabytes. Root the active sources of
#      /home/agent via the user gcroots dir (nix >= 2.19 honors
#      ~/.config/nix/gcroots for `nix-collect-garbage` run as that user).
{
  flake.nixosModules.flakeGc =
    {
      pkgs,
      ...
    }:
    let
      # Hardcoded: the agent user owns the flake repos and direnv profiles on
      # both hosts that import this module.
      agentHome = "/home/agent";
      gcRoots = "${agentHome}/.config/nix/gcroots";

      flakeGcRefresh = pkgs.writeShellScript "flake-gc-refresh" ''
        set +e
        ${pkgs.coreutils}/bin/mkdir -p ${gcRoots}

        # Root active flake sources. --no-refresh: no network, no copy of a
        # dirty tree. One failing repo must not abort the run.
        for dir in $(${pkgs.findutils}/bin/find ${agentHome} -maxdepth 3 -name flake.nix \
            -not -path "*/.git/*" -printf '%h\n' | ${pkgs.coreutils}/bin/sort -u); do
          path=$(nix flake metadata --no-refresh --json "$dir" 2>/dev/null \
            | ${pkgs.jq}/bin/jq -r .path) || true
          if [ -n "$path" ] && [ -d "$path" ]; then
            ${pkgs.coreutils}/bin/ln -sfn "$path" ${gcRoots}/$(${pkgs.coreutils}/bin/basename "$dir")
          fi
        done

        # Prune stale nix-direnv profiles (one per devshell hash).
        for d in ${agentHome}/.cache/nix/profiles ${agentHome}/.local/state/nix/profiles; do
          [ -d "$d" ] && ${pkgs.findutils}/bin/find "$d" -maxdepth 1 -mtime +30 -exec ${pkgs.coreutils}/bin/rm -rf {} +
        done

        nix-collect-garbage
      '';
    in
    {
      systemd.services.flake-gc-refresh = {
        description = "Root flake sources, prune stale direnv profiles, collect garbage";
        path = [
          pkgs.nix
          pkgs.jq
        ];
        serviceConfig = {
          Type = "oneshot";
          User = "agent";
          ExecStart = "${flakeGcRefresh}";
        };
      };

      systemd.timers.flake-gc-refresh = {
        description = "Weekly flake-gc refresh";
        wantedBy = [ "timers.target" ];
        partOf = [ "flake-gc-refresh.service" ];
        timerConfig = {
          OnCalendar = "weekly";
          RandomizedDelaySec = "1h";
          Persistent = true;
        };
      };
    };
}
