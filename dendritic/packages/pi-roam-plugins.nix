{
  perSystem =
    { pkgs, ... }:
    let
      inherit (pkgs) lib;
      agentSte = pkgs.stdenv.mkDerivation {
        pname = "agent-ste";
        version = "0.5.2";
        src = pkgs.fetchurl {
          url = "https://registry.npmjs.org/agent-ste/-/agent-ste-0.5.2.tgz";
          hash = "sha512-2SN3SCeShRYXpqXLrqfjKy5pMt3Uqr3X19Z9vQMVjUpQbwj94iUIOtrAg1mJizFBmq3XxjhghU8hxB0DeFKdLw==";
        };
        nativeBuildInputs = [
          pkgs.gnutar
          pkgs.makeWrapper
          pkgs.nodejs_22
        ];
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out/libexec/agent-ste $out/bin
          cp -R . $out/libexec/agent-ste/
          makeWrapper ${pkgs.nodejs_22}/bin/node $out/bin/ste-lint \
            --add-flags $out/libexec/agent-ste/bin/ste-lint.mjs
          runHook postInstall
        '';
        meta = {
          description = "Simplified Technical English lint engine and CLI";
          homepage = "https://github.com/ctotheameron/agent-ste";
          license = lib.licenses.mit;
          mainProgram = "ste-lint";
          platforms = lib.platforms.unix;
        };
      };

      # The plugin keeps its source imports relative. Stage the published runtime
      # into a real plugin directory during the Nix build; no generated files are
      # committed in the submodule or in the plugin source checkout.
      agentStePlugin = pkgs.runCommand "agent-ste-plugin" { } ''
        mkdir -p $out
        cp -R ${./../pi-roam-plugins/agent-ste}/. $out/
        chmod -R u+w $out
        rm -rf $out/runtime
        cp -R ${agentSte}/libexec/agent-ste/dist $out/runtime
      '';

      # Keep the upstream submodule unchanged. Stage a real plugin copy with the
      # manifest icon used by this Pi Roam installation.
      hindsightPlugin = pkgs.runCommand "pi-roam-hindsight-plugin" { } ''
        mkdir -p $out
        cp -R ${../../vendor/Diffuzmetall/pi-roam-hindsight}/. $out/
        chmod -R u+w $out
        rm -rf $out/.git
        sed -i '/"title": "Hindsight memory",/a "icon": "memory",' $out/plugin.json
      '';

      modernUiPlugin = pkgs.runCommand "pi-roam-modern-ui-plugin" { } ''
        mkdir -p $out
        cp -R ${../../vendor/zhboner/pi-roam-modern-ui}/. $out/
        chmod -R u+w $out
        rm -rf $out/.git
        sed -i '/"title": "Island",/a "icon": "layers",' $out/plugin.json
      '';

      piWebAccess = pkgs.buildNpmPackage {
        pname = "pi-web-access";
        version = "0.41.0";
        src = ../../vendor/nicobailon/pi-web-access;
        npmDepsHash = "sha256-AuyRQCMcdPzkttqel4xUr0/lW+YkDGLufas45WMLZcg=";
        npmFlags = [ "--legacy-peer-deps" ];
        npmBuildScript = "build";
        nativeBuildInputs = [ pkgs.makeWrapper ];
        installPhase = ''
          runHook preInstall
          npm prune --omit=dev --offline
          mkdir -p $out/libexec/pi-web-access $out/bin
          cp -R dist package.json node_modules $out/libexec/pi-web-access/
          makeWrapper ${pkgs.nodejs_22}/bin/node $out/bin/pi-web-access-mcp \
            --add-flags $out/libexec/pi-web-access/dist/mcp-cli.js
          runHook postInstall
        '';
        meta = {
          description = "Web search, URL fetching and source access MCP server";
          homepage = "https://github.com/nicobailon/pi-web-access";
          license = lib.licenses.mit;
          mainProgram = "pi-web-access-mcp";
          platforms = lib.platforms.unix;
        };
      };
    in
    {
      packages = {
        inherit agentSte piWebAccess;
        "agent-ste" = agentSte;
        "agent-ste-plugin" = agentStePlugin;
        "pi-roam-hindsight-plugin" = hindsightPlugin;
        "pi-roam-modern-ui-plugin" = modernUiPlugin;
        "pi-web-access" = piWebAccess;
      };
    };
}
