{ moduleWithSystem, inputs, ... }:
{
  flake.nixosModules.piRoam = moduleWithSystem (
    { self' }:
    { pkgs, ... }:
    let
      piRoam = self'.packages.piRoam;
      system = pkgs.stdenv.hostPlatform.system;
      piWebAccess = self'.packages."pi-web-access";
      agentSte = self'.packages."agent-ste";
      codegraph = inputs.codegraph.packages.${system}.default;
      bladebro = self'.packages.bladebro;
      bloodBrowser = self'.packages."blood-browser";
      hindsight = self'.packages."pi-roam-hindsight-plugin";
      modernUi = self'.packages."pi-roam-modern-ui-plugin";
      inherit (pkgs) coreutils chromium git;
      piRoamPlugins = {
        ramsaylocal = ./../pi-roam-plugins/ramsaylocal;
        "transparent-compact-pi" = ./../pi-roam-plugins/transparent-compact;
        "filter-output" = ./../pi-roam-plugins/filter-output;
        "pi-web-access" = ./../pi-roam-plugins/pi-web-access;
        "pi-codegraph" = ./../pi-roam-plugins/pi-codegraph;
        "rpiv-ask-user-question" = ./../pi-roam-plugins/rpiv-ask-user-question;
        "agent-ste" = self'.packages."agent-ste-plugin";
        chisle = ./../pi-roam-plugins/chisle;
        "pi-token-speed" = ./../pi-roam-plugins/pi-token-speed;
        "pi-roam-typography" = ./../pi-roam-plugins/pi-roam-typography;
      };
      mcpConfig = {
        mcpServers = {
          bladebro = {
            command = "${coreutils}/bin/env";
            args = [
              "BLADE_HOME=/home/agent/.local/share/pi-bladebro-pi-roam"
              "CHROME_PATH=${chromium}/bin/chromium"
              "${bladebro}/bin/bladebro"
              "mcp"
            ];
          };
          blood_browser = {
            command = "${bloodBrowser}/bin/blood-browser";
            args = [ "mcp" ];
            cwd = "/home/agent";
          };
          codegraph = {
            command = "${codegraph}/bin/codegraph";
            args = [
              "serve"
              "--mcp"
              "--path"
              "/home/agent/NixConfig"
            ];
            cwd = "/home/agent";
          };
          web_access = {
            command = "${piWebAccess}/bin/pi-web-access-mcp";
            args = [ ];
            cwd = "/home/agent";
          };
        };
      };
      hindsightConfig = { bankId, optInPaths }: {
        harnesses = {
          "pi-roam" = {
            serverMode = "self-hosted";
            apiUrl = "http://127.0.0.1:18888";
            inherit bankId;
            dynamicBankId = false;
            resolveWorktrees = false;
            optInOnly = true;
            inherit optInPaths;
            autoInject = "none";
            retainSessions = false;
            writeTools = false;
            autoSeed = false;
            gitIngest = "none";
            manageBankConfig = false;
            injectSubagents = false;
            retainSubagents = false;
            pageTriggerType = "manual";
            requireGitRepo = false;
          };
        };
      };
      mainHindsightConfig = hindsightConfig {
        bankId = "hermes-main";
        optInPaths = [
          "/home/agent/NixConfig.pi-roam-plugin-impl"
          "/home/agent/.local/share/pi"
        ];
      };
      altStateDir = "/var/lib/pi-roam-alt";
      altWorkspace = "${altStateDir}/workspace";
      altEnvironment = [
        "HOME=${altStateDir}"
        "XDG_CONFIG_HOME=${altStateDir}/.config"
        "XDG_DATA_HOME=${altStateDir}/.local/share"
        "XDG_STATE_HOME=${altStateDir}/.local/state"
        "XDG_CACHE_HOME=${altStateDir}/.cache"
      ];
      altMcpConfig = {
        mcpServers = {
          bladebro = {
            command = "${coreutils}/bin/env";
            args = altEnvironment ++ [
              "BLADE_HOME=${altStateDir}/.local/share/pi-bladebro-pi-roam"
              "CHROME_PATH=${chromium}/bin/chromium"
              "${bladebro}/bin/bladebro"
              "mcp"
            ];
            cwd = altWorkspace;
          };
          blood_browser = {
            command = "${coreutils}/bin/env";
            args = altEnvironment ++ [
              "${bloodBrowser}/bin/blood-browser"
              "mcp"
            ];
            cwd = altWorkspace;
          };
          codegraph = {
            command = "${coreutils}/bin/env";
            args = altEnvironment ++ [
              "${codegraph}/bin/codegraph"
              "serve"
              "--mcp"
              "--path"
              altWorkspace
            ];
            cwd = altWorkspace;
          };
          web_access = {
            command = "${coreutils}/bin/env";
            args = altEnvironment ++ [ "${piWebAccess}/bin/pi-web-access-mcp" ];
            cwd = altWorkspace;
          };
        };
      };
      altHindsightConfig = hindsightConfig {
        bankId = "hermes-alt";
        optInPaths = [ altStateDir ];
      };
      altMcpConfigFile = pkgs.writeText "pi-roam-alt-mcp.json" (builtins.toJSON altMcpConfig);
      altHindsightConfigFile = pkgs.writeText "pi-roam-alt-hindsight.json" (
        builtins.toJSON altHindsightConfig
      );
      modernUiInstall = ''
        rm -rf "$plugin_root/pi-roam-theme-island"
        mkdir -p "$plugin_root/pi-roam-theme-island"
        cp -R ${modernUi}/. "$plugin_root/pi-roam-theme-island/"
        chmod -R u+w "$plugin_root/pi-roam-theme-island"
      '';
    in
    {
      systemd = {
        services = {
          pi-roam = {
            description = "Pi Roam personal server";
            wantedBy = [ "multi-user.target" ];
            after = [ "network-online.target" ];
            wants = [ "network-online.target" ];
            path = [
              coreutils
              git
              piWebAccess
              agentSte
              codegraph
              bladebro
              bloodBrowser
            ];
            serviceConfig = {
              User = "agent";
              Group = "agent";
              WorkingDirectory = "/home/agent";
              ExecStart = "${piRoam}/bin/pi-roam server --host 127.0.0.1 --port 8799 --public-host pi-roam.dab-octatonic.ts.net";
              Environment = [
                "HOME=/home/agent"
                "XDG_CONFIG_HOME=/home/agent/.config"
                "XDG_DATA_HOME=/home/agent/.local/share"
                "XDG_STATE_HOME=/home/agent/.local/state"
                "XDG_CACHE_HOME=/home/agent/.cache"
                "CODEGRAPH_BIN=${codegraph}/bin/codegraph"
              ];
              Restart = "on-failure";
              RestartSec = 5;
            };
          };
          pi-roam-alt-home = {
            description = "Seed the alt Pi Roam profile";
            wantedBy = [ "multi-user.target" ];
            before = [ "pi-roam-alt.service" ];
            path = [ coreutils ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              User = "pi-roam-alt";
              Group = "pi-roam-alt";
              WorkingDirectory = altStateDir;
              UMask = "0077";
            };
            script = ''
              root=${altStateDir}
              mkdir -p "$root/.config/pi/server/default" "$root/.config/pi/plugins" "$root/.local/share" "$root/.local/state" "$root/.cache" "$root/.hindsight" "$root/workspace"
              cp ${altMcpConfigFile} "$root/.config/pi/server/default/mcp.json"
              cp ${altHindsightConfigFile} "$root/.hindsight/coding-agent.json"
              chmod 600 "$root/.config/pi/server/default/mcp.json" "$root/.hindsight/coding-agent.json"
              plugin_root="$root/.config/pi/plugins"
              ${pkgs.lib.concatMapStrings (name: ''
                rm -rf "$plugin_root/matt.${name}"
                mkdir -p "$plugin_root/matt.${name}"
                cp -R ${piRoamPlugins.${name}}/. "$plugin_root/matt.${name}/"
                chmod -R u+w "$plugin_root/matt.${name}"
              '') (builtins.attrNames piRoamPlugins)}
              rm -rf "$plugin_root/ubuntu.hindsight"
              mkdir -p "$plugin_root/ubuntu.hindsight"
              cp -R ${hindsight}/. "$plugin_root/ubuntu.hindsight/"
              chmod -R u+w "$plugin_root/ubuntu.hindsight"
              ${modernUiInstall}
            '';
          };
          pi-roam-alt = {
            description = "Pi Roam personal server (alt profile)";
            wantedBy = [ "multi-user.target" ];
            after = [
              "network-online.target"
              "pi-roam-alt-home.service"
            ];
            wants = [ "network-online.target" ];
            unitConfig.Requires = [ "pi-roam-alt-home.service" ];
            path = [
              coreutils
              git
              piWebAccess
              agentSte
              codegraph
              bladebro
              bloodBrowser
            ];
            serviceConfig = {
              User = "pi-roam-alt";
              Group = "pi-roam-alt";
              WorkingDirectory = altWorkspace;
              ExecStart = "${piRoam}/bin/pi-roam server --host 127.0.0.1 --port 8800 --public-host pi-roam-alt.dab-octatonic.ts.net";
              Environment = altEnvironment ++ [ "CODEGRAPH_BIN=${codegraph}/bin/codegraph" ];
              Restart = "on-failure";
              RestartSec = 5;
              UMask = "0077";
            };
          };
        };
      };

      users.groups.pi-roam-alt = { };
      users.users.pi-roam-alt = {
        isSystemUser = true;
        group = "pi-roam-alt";
        home = altStateDir;
        createHome = true;
        homeMode = "0700";
        shell = pkgs.bashInteractive;
      };

      # Pi Roam rejects plugin files symlinked outside its root. Install real copies.
      home-manager.users.agent.home = {
        file = {
          ".config/pi/server/default/mcp.json".text = builtins.toJSON mcpConfig;
        };
        activation.piRoamPlugins = inputs.home-manager.lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          plugin_root="$HOME/.config/pi/plugins"
          ${pkgs.lib.concatMapStrings (name: ''
            rm -rf "$plugin_root/matt.${name}"
            mkdir -p "$plugin_root/matt.${name}"
            cp -R ${piRoamPlugins.${name}}/. "$plugin_root/matt.${name}/"
            chmod -R u+w "$plugin_root/matt.${name}"
          '') (builtins.attrNames piRoamPlugins)}
          rm -rf "$plugin_root/ubuntu.hindsight"
          mkdir -p "$plugin_root/ubuntu.hindsight"
          cp -R ${hindsight}/. "$plugin_root/ubuntu.hindsight/"
          chmod -R u+w "$plugin_root/ubuntu.hindsight"
          ${modernUiInstall}
          mkdir -p "$HOME/.hindsight"
          rm -f "$HOME/.hindsight/coding-agent.json"
          cp ${pkgs.writeText "pi-roam-hindsight-config.json" (builtins.toJSON mainHindsightConfig)} "$HOME/.hindsight/coding-agent.json"
          chmod 0600 "$HOME/.hindsight/coding-agent.json"
        '';
      };
    }
  );
}
