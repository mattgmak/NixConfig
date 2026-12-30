_: {
  perSystem =
    { pkgs, ... }:
    let
      halotop = pkgs.callPackage (
        {
          lib,
          stdenv,
          fetchurl,
        }:
        stdenv.mkDerivation {
          pname = "halotop";
          version = "0.2.6-halotop.2";

          src = fetchurl {
            url = "https://github.com/kamjin3086/halotop/releases/download/v0.2.6-halotop.2/halotop";
            hash = "sha256-WgGEANWfQNi5UNumvp4M+zNkDh94VDSi34COZi3EGRE=";
          };

          dontUnpack = true;
          dontBuild = true;

          nativeBuildInputs = [ pkgs.autoPatchelfHook ];
          buildInputs = [
            pkgs.libdrm
            pkgs.stdenv.cc.cc.lib
          ];

          installPhase = ''
            runHook preInstall
            install -Dm755 $src $out/bin/halotop
            runHook postInstall
          '';

          meta = {
            description = "Strix Halo unified-memory fork of amdtop";
            homepage = "https://github.com/kamjin3086/halotop";
            license = lib.licenses.asl20;
            sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
            platforms = [ "x86_64-linux" ];
            mainProgram = "halotop";
          };
        }
      ) { };
    in
    {
      packages = pkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
        inherit halotop;
      };
    };
}
