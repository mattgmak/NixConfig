_: {
  perSystem =
    { pkgs, ... }:
    let
      src = pkgs.applyPatches {
        src = pkgs.fetchFromGitHub {
          owner = "jscr3ator";
          repo = "Fretlark";
          rev = "8905d0b07ee977b2627b6c59e08c138799d3dff8";
          hash = "sha256-js0enQDv8yJ7NjwZvt121czz39TTTuU8bLFmknyMsDE=";
        };
        patches = [
          ./fretlark-origin.patch
          ./fretlark-unlimited.patch
        ];
      };
      imageTag = "8905d0b-origin1-unlimited1";
      fullName = "localhost/fretlark:${imageTag}";
      baseImage = "docker.io/library/node@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e";
      buildScript = pkgs.writeShellApplication {
        name = "fretlark-image-build";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnused
        ];
        text = ''
          set -euo pipefail

          export HOME="''${STATE_DIRECTORY:-/var/lib/fretlark-image-build}"
          mkdir -p "$HOME/.local/share/containers/storage" "$HOME/.config"

          if podman image exists ${fullName} 2>/dev/null; then
            exit 0
          fi

          dockerfile=$(mktemp)
          trap 'rm -f "$dockerfile"' EXIT
          sed 's|^FROM node:22-slim$|FROM ${baseImage}|' \
            ${src}/Dockerfile > "$dockerfile"

          podman build \
            --isolation=chroot \
            --network=host \
            --pull=always \
            -t ${fullName} \
            -f "$dockerfile" \
            ${src}
        '';
      };
    in
    {
      packages.fretlark-image =
        pkgs.runCommand "fretlark-image-${imageTag}" { } ''
          mkdir -p $out/bin
          ln -s ${buildScript}/bin/fretlark-image-build $out/bin/fretlark-image-build
        ''
        // {
          passthru = {
            inherit fullName;
          };
        };
    };
}
