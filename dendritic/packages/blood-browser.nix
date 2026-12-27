{
  perSystem =
    { pkgs, ... }:
    let
      version = "0.1.10";

      platformAttrs = {
        "x86_64-linux" = {
          url = "https://github.com/context-dot-dev/blood-browser/releases/download/v0.1.10/blood-browser-linux-x64.gz";
          hash = "sha256-ypl4YxqB2C0bIV4g6x/RoQf5wsa2K1V6qaX6Dwuzk18=";
        };
        "aarch64-linux" = {
          url = "https://github.com/context-dot-dev/blood-browser/releases/download/v0.1.10/blood-browser-linux-arm64.gz";
          hash = "sha256-PgvA5t6Jg1pIGq3pWQFk3S7KfQWItfwWNQ+j5UmkXJI=";
        };
        "aarch64-darwin" = {
          url = "https://github.com/context-dot-dev/blood-browser/releases/download/v0.1.10/blood-browser-macos-arm64.gz";
          hash = "sha256-fsylEJaANdx68yVZn5gENV1hDMoyWstsTn5SEb3QwYE=";
        };
      };

      attrs =
        platformAttrs.${pkgs.stdenv.hostPlatform.system}
          or (throw "blood-browser: unsupported platform ${pkgs.stdenv.hostPlatform.system}");
    in
    {
      packages.blood-browser = pkgs.stdenv.mkDerivation {
        pname = "blood-browser";
        inherit version;

        src = pkgs.fetchurl {
          inherit (attrs) url;
          inherit (attrs) hash;
        };

        nativeBuildInputs = [ pkgs.gzip ];

        dontUnpack = true;
        dontBuild = true;
        dontFixup = true;

        installPhase = ''
          runHook preInstall
          mkdir -p $out/bin
          ${pkgs.gzip}/bin/gzip -dc $src > $out/bin/blood-browser
          chmod 755 $out/bin/blood-browser
          runHook postInstall
        '';

        meta = with pkgs.lib; {
          description = "Headless browser for AI agents";
          homepage = "https://github.com/context-dot-dev/blood-browser";
          license = licenses.mit;
          sourceProvenance = with sourceTypes; [ binaryNativeCode ];
          platforms = builtins.attrNames platformAttrs;
          mainProgram = "blood-browser";
        };
      };
    };
}
