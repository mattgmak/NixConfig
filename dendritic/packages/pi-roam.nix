{
  perSystem =
    { pkgs, ... }:
    let
      inherit (pkgs) lib;
      baseUrl = "https://dl.earendil.com/pi-roam/stable/files/";
      build = "202612251826";
      piRoamAsset = {
        file = "pi-roam-202612251826.tar.gz";
        hash = "sha256-tpoNGNhXdlMx3YtADPGiAruUoZi/QPevSfEzmAGEbQk=";
      };
      nodeAssets = {
        x86_64-linux = {
          file = "node-v26.15.1-esbuild-0.28.2-linux-x64-atomic-5d56a4356945d72d0279f4c3.tar.gz";
          hash = "sha256-XVakNWlF1y0CefTDY5EDo5PdfRl1C92wAzI54ppUyL8=";
        };
        aarch64-linux = {
          file = "node-v26.15.1-esbuild-0.28.2-linux-arm64-atomic-8af50749802af8f85daf9e88.tar.gz";
          hash = "sha256-ivUHSYAq+Phdr56I/b0OIZ5eoc6zQhzdrI65qMXAonc=";
        };
      };
      piEnvAssets = {
        android-arm64 = {
          file = "pi-env-1.12.0-build.202612251826-android-arm64.tar.gz";
          hash = "sha256-HrPrO2cL89fPDwxhM3wKG+EExUnX41/h1LerIPVjBss=";
        };
        android-x64 = {
          file = "pi-env-1.12.0-build.202612251826-android-x64.tar.gz";
          hash = "sha256-djDdfHC9Y7HuJQ5Yay+vylcvi/eFNXxeCgNlzQGqx2c=";
        };
        darwin-arm64 = {
          file = "pi-env-1.12.0-build.202612251826-darwin-arm64.tar.gz";
          hash = "sha256-xmEfaZWLWrLnkOvoZ/EwCY3jdB0E0diHrleFDi2TQKA=";
        };
        darwin-x64 = {
          file = "pi-env-1.12.0-build.202612251826-darwin-x64.tar.gz";
          hash = "sha256-7mswMVicTgsiQDIP+Cn6NRKAgyRNke6kdwpyoDjg8r4=";
        };
        linux-arm64 = {
          file = "pi-env-1.12.0-build.202612251826-linux-arm64.tar.gz";
          hash = "sha256-Ztg/MOm8rnnYmyHHAd/Mx/7WOhh0Ph7hkNALVY/5hrc=";
        };
        linux-x64 = {
          file = "pi-env-1.12.0-build.202612251826-linux-x64.tar.gz";
          hash = "sha256-UJDtl3qz8ZBIpnVF7awYi1dK8/dNPi0D7uAsHkX6lx0=";
        };
        windows-arm64 = {
          file = "pi-env-1.12.0-build.202612251826-windows-arm64.tar.gz";
          hash = "sha256-qwwybp4ZrjQgi+wtTBtCkQIAJSaAWBI2fjJ9PzTIku4=";
        };
        windows-x64 = {
          file = "pi-env-1.12.0-build.202612251826-windows-x64.tar.gz";
          hash = "sha256-MJe84sqo2bDtFbiPA+O5YIW8fl76k2yvpuN9u9jhps0=";
        };
      };
      asset = value: {
        url = "${baseUrl}${value.file}";
        inherit (value) hash;
      };
      nodeAsset =
        nodeAssets.${pkgs.stdenv.hostPlatform.system}
          or (throw "pi-roam: unsupported platform ${pkgs.stdenv.hostPlatform.system}");
      piRoamSrc = pkgs.fetchurl (asset piRoamAsset);
      nodeSrc = pkgs.fetchurl (asset nodeAsset);
      piEnvSources = lib.mapAttrs (_: value: pkgs.fetchurl (asset value)) piEnvAssets;
      piEnvUnpack = lib.concatMapStrings (src: ''
        tar -xf ${src} -C pi-env
      '') (builtins.attrValues piEnvSources);
      libc = lib.getLib pkgs.stdenv.cc.libc;
      nodeLoader =
        if pkgs.stdenv.hostPlatform.isx86_64 then "ld-linux-x86-64.so.2" else "ld-linux-aarch64.so.1";
    in
    {
      packages.piRoam = pkgs.stdenv.mkDerivation {
        pname = "pi-roam";
        version = build;
        src = piRoamSrc;
        dontConfigure = true;
        dontBuild = true;
        dontFixup = true;
        dontStrip = true;
        nativeBuildInputs = [
          pkgs.gnutar
          pkgs.gzip
        ]
        ++ lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.patchelf;
        unpackPhase = ''
          runHook preUnpack
          mkdir -p roam node pi-env
          tar -xf "$src" -C roam
          tar -xf ${nodeSrc} -C node
          ${piEnvUnpack}
          chmod -R u+w roam node pi-env
          runHook postUnpack
        '';
        patchPhase = lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
          runHook prePatch
          patchelf --set-interpreter "${libc}/lib/${nodeLoader}" \
            --set-rpath '$ORIGIN/../lib:'"${libc}/lib:${pkgs.stdenv.cc.cc.lib}/lib" node/bin/node
          runHook postPatch
        '';
        installPhase = ''
          runHook preInstall
          mkdir -p $out/bin $out/node $out/pi-env
          cp -a roam/bin/pi-roam $out/bin/pi-roam
          cp -a roam/node_modules $out/node_modules
          cp -a node/. $out/node/
          cp -a pi-env/. $out/pi-env/
          runHook postInstall
        '';
        meta = {
          description = "Pi Roam with its official Node and pi-env release assets";
          homepage = baseUrl;
          mainProgram = "pi-roam";
          sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
          platforms = builtins.attrNames nodeAssets;
        };
      };
    };
}
