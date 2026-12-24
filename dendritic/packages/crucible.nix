{
  perSystem =
    { pkgs, ... }:
    let
      version = "0.57.0";
      rocmVersion = "10.2.0";
    in
    {
      packages.crucible = pkgs.stdenv.mkDerivation {
        pname = "crucible";
        inherit version;

        src = pkgs.fetchurl {
          url = "https://github.com/jaedync/crucible-strix-halo/releases/download/v${version}/crucible-v${version}-linux-x86_64-gfx1151.tar.gz";
          hash = "sha256-f77idE6WeOr5js+FXVuIVSrm098G3ctZfsHci9ZalbY=";
        };

        runtimeSrc = pkgs.fetchurl {
          url = "https://stable.repo.amd.com/rocm/core/whl-next/rocm-sdk-core/rocm_sdk_core-${rocmVersion}-py3-none-linux_x86_64.whl";
          hash = "sha256-AkWmlMdVGjF6eGZvL8UYyHtA2ftk4tdvHw76Fl5XlCg=";
        };

        nativeBuildInputs = [
          pkgs.gnutar
          pkgs.gzip
          pkgs.unzip
          pkgs.makeWrapper
        ];

        dontFixup = true;
        dontStrip = true;

        unpackPhase = ''
          runHook preUnpack
          mkdir -p source runtime
          ${pkgs.lib.getExe pkgs.gnutar} -zxf $src -C source
          ${pkgs.lib.getExe pkgs.unzip} -q $runtimeSrc -d runtime
          runHook postUnpack
        '';

        installPhase = ''
          runHook preInstall
          mkdir -p $out/lib/crucible $out/lib/rocm/llvm/lib $out/lib/rocm/rocm_sysdeps/lib $out/bin
          cp -a source/. $out/lib/crucible/
          cp -a runtime/_rocm_sdk_core/lib/*.so* $out/lib/rocm/
          cp -a runtime/_rocm_sdk_core/lib/llvm/lib/libLLVM.so.* $out/lib/rocm/llvm/lib/
          cp -a runtime/_rocm_sdk_core/lib/llvm/lib/libclang-cpp.so.* $out/lib/rocm/llvm/lib/
          cp -a runtime/_rocm_sdk_core/lib/rocm_sysdeps/lib/. $out/lib/rocm/rocm_sysdeps/lib/
          cp -a runtime/_rocm_sdk_core/lib/rocm_sysdeps/share $out/lib/rocm/rocm_sysdeps/
          makeWrapper $out/lib/crucible/crucible $out/bin/crucible \
            --set LD_LIBRARY_PATH "$out/lib/rocm" \
            --set CRUCIBLE_NO_UPDATE_CHECK 1
          runHook postInstall
        '';

        meta = with pkgs.lib; {
          description = "Crucible inference engine for Strix Halo";
          homepage = "https://github.com/jaedync/crucible-strix-halo";
          sourceProvenance = with sourceTypes; [ binaryNativeCode ];
          platforms = [ "x86_64-linux" ];
          mainProgram = "crucible";
        };
      };
    };
}
