# Hermes Agent on Ramsay. Native mode, no dedicated hermes user. The main
# tenant runs as user agent with root /home/agent/hermes, so it reaches the
# NixConfig checkout and every worktree without a sudo wrapper. Local models
# run through llama-swap on 127.0.0.1:9292. The firewall drops the LAN and trusts
# tailscale0, so every port here is tailnet-only. The Gateway API binds 8642
# for REST and the backend binds 9119 for the dashboard routes and the
# /api/ws JSON-RPC transport. The gateway serves the Webapp on 9121
# (svc:hermes-webapp), and the webui binds loopback. Tailscale serve publishes
# the webui, the Webapp and the API on 443 and the dashboard on 8443. A second
# tenant — user hermes-alt, root /var/lib/hermes-alt — mirrors the first on
# 8643, 9120, 9122 and 8788 as svc:hermes-api-alt, svc:hermes-webapp-alt and
# svc:hermes-webui-alt. The HUI+ bridges bind 8792 (main) and 8791 (alt) on
# loopback and publish as svc:hermes-bridge and svc:hermes-bridge-alt on 443.
{ inputs, ... }:
{
  flake.nixosModules.hermes =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      hindsightStreamSource = pkgs.fetchFromGitHub {
        owner = "vectorize-io";
        repo = "hindsight";
        rev = "7dcd90ed76fe565b22fbc47a520b71963196f09f";
        hash = "sha256-lvCMoLXQ+lt+wmP3lZHZU1+kALLc4O2fcVBGXR5KyFw=";
      };
      hindsightStreamFiles = pkgs.runCommand "hindsight-stream-files" { } ''
        mkdir -p $out
        cp -r ${hindsightStreamSource}/hindsight-api-slim $out/hindsight-api-slim
        chmod -R u+w $out/hindsight-api-slim
        cd $out
        patch -p1 < ${../packages/hindsight-stream.patch}
      '';
      localBaseUrl = "http://127.0.0.1:9292/v1";
      githubReleaseRepos = pkgs.writeText "github-release-repos.txt" ''
        opensec-git/Pi-Bolt
        NousResearch/hermes-agent
        robbyczgw-cla/hermes-ui-plus
        danbiocchi/hermes-vcc-engine
        sagarmainkar/hermes-genui
        dellanio/hermes-kanban-empowered
        vectorize-io/hindsight
        Giton22/hermes-herald-push
        soymarketing/hermes-plugin-next-prompt
        MrNutellaKeks/hermes-afterthought
        jaedync/crucible-strix-halo
        liketrek/TREK
        tailscale/tailscale
      '';

      # The Qwen3-ASR server accepts only RIFF WAV. Hermes already hands the local
      # provider a WAV, so this helper uploads it and writes the transcript file that
      # provider requires. `jq -e` turns a missing .text (an error body) into a failure
      # instead of silence.
      qwenAsrSttScript = pkgs.writeShellScript "qwen-asr-stt" ''
        set -eu
        resp=$(${pkgs.curl}/bin/curl -sS -f -F "file=@$1" -F model=qwen3-asr-1.7b http://127.0.0.1:8181/v1/audio/transcriptions)
        printf '%s' "$resp" | ${pkgs.jq}/bin/jq -er '.text' > "$2/transcript.txt"
      '';
      # The flake input pins the release tag. Pass the tag into the install stamp,
      # which the CLI and Electron read, via the parameter override, not overrideAttrs.
      hermesVersion = "1.1.2";
      # The plugin imports hindsight_client and hindsight_embed at provider
      # init. Neither ships in the sealed Hermes venv, so both join
      # extraPythonPackages. Declared deps stay unlisted: each one already
      # lives in that venv, and the module collision check rejects a duplicate.
      # dontCheckRuntimeDeps suppresses the nixpkgs check that demands them.
      hindsightClientPy = pkgs.python3.pkgs.buildPythonPackage {
        pname = "hindsight-client";
        version = "1.4.1";
        format = "wheel";
        src = pkgs.fetchurl {
          url = "https://files.pythonhosted.org/packages/9f/f4/0e9ed5c563642e72fe4be0a167901b020e168136079e33afa6db2f8e9052/hindsight_client-1.4.1-py3-none-any.whl";
          hash = "sha256-SivJPMX4T++MWI6LWmpo7ooQpW/digw5zXq6p8Iv3y8=";
        };
        doCheck = false;
        dontCheckRuntimeDeps = true;
      };
      hindsightEmbedPy = pkgs.python3.pkgs.buildPythonPackage {
        pname = "hindsight-embed";
        version = "1.4.1";
        format = "wheel";
        src = pkgs.fetchurl {
          url = "https://files.pythonhosted.org/packages/41/88/d87900abd41fcf54814929a1bf371ff09d84d3f97e1a5971a4abc9dd9c7e/hindsight_embed-1.4.1-py3-none-any.whl";
          hash = "sha256-AXk9t2OXMfzLUmAPHo6tl7nivgNqQeZRlF+wC5FWNIo=";
        };
        doCheck = false;
        dontCheckRuntimeDeps = true;
      };
      agentPackage = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
        version = hermesVersion;
        extraPythonPackages = [
          hindsightClientPy
          hindsightEmbedPy
        ];
      };
      bloodPluginsSrc = pkgs.fetchurl {
        url = "https://github.com/SamueleBassoli/hermes-blood-plugins/archive/1789b959679f4df321150e92f0a4fbc4b9698ed6.tar.gz";
        hash = "sha256-ime0Zzh3eb2khGBWAn1bpYPHB0w2fpYiLqhR+upPKWc=";
      };
      webBloodPlugin = pkgs.stdenv.mkDerivation {
        pname = "web-blood";
        version = "0.1.0";
        src = bloodPluginsSrc;
        sourceRoot = "hermes-blood-plugins-1789b959679f4df321150e92f0a4fbc4b9698ed6";
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode plugins/web/blood/{__init__.py,plugin.yaml,provider.py} $out/
          runHook postInstall
        '';
      };

      browserBloodPlugin = pkgs.stdenv.mkDerivation {
        pname = "browser-blood";
        version = "0.1.0";
        src = bloodPluginsSrc;
        sourceRoot = "hermes-blood-plugins-1789b959679f4df321150e92f0a4fbc4b9698ed6";
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode plugins/browser/blood/{__init__.py,plugin.yaml,provider.py} $out/
          runHook postInstall
        '';
      };

      heraldPushPlugin = pkgs.stdenv.mkDerivation {
        pname = "herald-push";
        version = "0.7.2";
        src = pkgs.fetchurl {
          url = "https://github.com/Giton22/hermes-herald-push/archive/20d2ff9eb327798e6c0176b0c9db127f844294d1.tar.gz";
          hash = "sha256-dhaLMHK7KNCmDn8pJp0U+/LGInAWq1FgC0wkWS8NN5Y=";
        };
        sourceRoot = "hermes-herald-push-20d2ff9eb327798e6c0176b0c9db127f844294d1";
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode __init__.py plugin.yaml herald_push $out/
          runHook postInstall
        '';
      };

      nextPromptPlugin = pkgs.stdenv.mkDerivation {
        pname = "next-prompt";
        version = "0.3.8";
        src = pkgs.fetchurl {
          url = "https://github.com/soymarketing/hermes-plugin-next-prompt/archive/refs/tags/v0.3.8.tar.gz";
          hash = "sha256-aaTuZRfpUbKcMSoPw5psQchD7Lnfg7aX5DKH1frEuD8=";
        };
        sourceRoot = "hermes-plugin-next-prompt-0.3.8";
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode __init__.py plugin.yaml store.py dashboard desktop $out/
          runHook postInstall
        '';
      };

      afterthoughtPlugin = pkgs.stdenv.mkDerivation {
        pname = "afterthought";
        version = "0.1.1";
        src = pkgs.fetchurl {
          url = "https://github.com/MrNutellaKeks/hermes-afterthought/archive/62d563567ce8c491f376e3fd50d07b7eef862984.tar.gz";
          hash = "sha256-5cRtn/vAI3UpTPwi33ovPGMUuUQjo8ksenlOETMuimg=";
        };
        sourceRoot = "hermes-afterthought-62d563567ce8c491f376e3fd50d07b7eef862984";
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode __init__.py plugin.yaml afterthought_core $out/
          runHook postInstall
        '';
      };

      kanbanEmpoweredPlugin = pkgs.stdenv.mkDerivation {
        pname = "kanban-empowered";
        version = "0.5.0";
        src = pkgs.fetchurl {
          url = "https://github.com/dellanio/hermes-kanban-empowered/archive/refs/tags/v0.5.0.tar.gz";
          hash = "sha256-lh1gAaLDDQTWMGEve92KYVxGgOiDqt0B1HvJR/LzEfY=";
        };
        sourceRoot = "hermes-kanban-empowered-0.5.0";
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode __init__.py plugin.yaml ke dashboard desktop locales patches $out/
          runHook postInstall
        '';
      };

      # hermes-genui: generative-UI boards (charts, tables, plans) drawn in
      # Desktop and the webapp. desktop/ is the built plugin.js bundle the
      # loader reads from desktop-plugins/, so it ships next to the runtime
      # Python and hermes-main-desktop-plugins stages it like kanban's half.
      hermesGenuiPlugin = pkgs.stdenv.mkDerivation {
        pname = "hermes-genui";
        version = "0.6.1";
        src = pkgs.fetchurl {
          url = "https://github.com/sagarmainkar/hermes-genui/archive/refs/tags/v0.6.1.tar.gz";
          hash = "sha256-s/Pi0S6U959dG/wHr3LwowHHP3Y8wi50DiRo28Ruqw0=";
        };
        sourceRoot = "hermes-genui-0.6.1";
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode __init__.py plugin.yaml blocks core hooks recipes templates tools dashboard desktop $out/
          runHook postInstall
        '';
      };

      # hindsightPlugin ships the Hermes memory provider from vectorize-io.
      # config_schema.py goes along: the generic desktop panel imports it to
      # render the settings form.
      hindsightPlugin = pkgs.stdenv.mkDerivation {
        pname = "hindsight";
        version = "2.1.3";
        src = pkgs.fetchFromGitHub {
          owner = "vectorize-io";
          repo = "hindsight";
          rev = "fc7ea87f381ddba852e4038da6d8fb1539415ec7";
          hash = "sha256-hgHYJMGT5SES8/05dOXckbXIjhL95tBA3Wv7DAviFag=";
        };
        dontUnpack = true;
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out
          cp -r --no-preserve=mode $src/hindsight-integrations/hermes/{__init__.py,plugin.yaml,config_schema.py,embedded.py,settings.py,sessions.py,templates.py,setup.py} $out/
          sed -i '/requires_hermes/d' $out/plugin.yaml
          runHook postInstall
        '';
      };

      # The npm package ships the HUI+ skill next to the CLI. hermesHomeFiles takes
      # one entry per file, so list every regular file of the skill dir: SKILL.md
      # plus the references/ level. The alt seed script links the same dir.
      hermesUiSkillDir = "${pkgs.hermesUiPlusBridge}/lib/node_modules/hermes-ui-plus-bridge/skill/hermes-ui";
      hermesUiSkillFiles =
        let
          regularFiles =
            dir: builtins.attrNames (lib.filterAttrs (_: type: type == "file") (builtins.readDir dir));
          refFiles = lib.optionals (builtins.pathExists "${hermesUiSkillDir}/references") (
            map (name: "references/${name}") (regularFiles "${hermesUiSkillDir}/references")
          );
        in
        lib.listToAttrs (
          map (name: {
            name = "skills/hermes-ui/${name}";
            value = "${hermesUiSkillDir}/${name}";
          }) ((regularFiles hermesUiSkillDir) ++ refFiles)
        );

      # The alt tenant. A second user owns a second root, so the agent account
      # has no path into it. The alt profile home is the DEFAULT home under the
      # alt root, still hermes-alt-owned. The module holds one option set, so
      # these units copy the native unit shape by hand.
      altStateDir = "/var/lib/hermes-alt";
      altProfileHome = "${altStateDir}/.hermes";
      # Upstream for tailscale serve --http=80 on svc:hermes-api-alt.
      altStaticPort = 8761;
      # The module's own renderers, so the alt config.yaml and .env match the
      # shape the package expects, including the _config_version stamp.
      altCommon = import (inputs.hermes-agent + "/nix/moduleCommon.nix") {
        inherit lib;
      };
      # The main gateway holds 8642, and api_server.py reads extra.port before
      # the API_SERVER_PORT env var, so both sources carry 8643 here. The CORS
      # list names the alt origins because the main list rejects them.
      altEnvironment =
        builtins.removeAttrs config.services.hermes-agent.environment [
          "API_SERVER_CORS_ORIGINS"
          "WEBHOOK_ENABLED"
          "WEBHOOK_PORT"
        ]
        // {
          API_SERVER_PORT = "8643";
          WEBHOOK_ENABLED = "false";
          API_SERVER_CORS_ORIGINS = "https://hermes-api-alt.dab-octatonic.ts.net,https://hermes-webui-alt.dab-octatonic.ts.net";
          HERMES_DASHBOARD_SESSION_TOKEN = "file:${
            config.age.secrets."hermes-dashboard-session-token-alt".path
          }";
        };
      altAgentCfg = {
        environment = altEnvironment;
        package = agentPackage;
        # gateway.standalone keeps the alt gateway out of the main gateway's
        # multiplexer, which is the one rule host_attach.py allows a second
        # gateway to break.
        settings =
          lib.recursiveUpdate
            (
              config.services.hermes-agent.settings
              // {
                platforms = builtins.removeAttrs (config.services.hermes-agent.settings.platforms or { }) [
                  "webhook"
                ];
                mcp_servers = builtins.removeAttrs
                  config.services.hermes-agent.settings.mcp_servers
                  [ "trek" ];
              }
            )
            {
              gateway.standalone = true;
              model.default_headers = {
                "X-Kiln-Client" = "hermes-alt";
              };
              platforms.api_server.extra.port = 8643;
              # The alt tenant does not expose the webhook platform.
              platforms.webhook = {
                enabled = false;
                extra = {
                  host = "127.0.0.1";
                  port = 8644;
                  routes = { };
                };
              };
              # The alt plugin needs its own port and secret. The main plugin holds
              # 8646, and the main secret belongs to another user.
              plugins.entries.hermes-ui-plus.settings.server.port = 8647;
              plugins.entries.hermes-ui-plus.settings.server.secret_file =
                config.age.secrets."hui-plugin-secret-alt".path;
              # The main config points the Dashboard link at the main dashboard, so
              # the alt config needs its own URL.
              webui.dashboard.url = "https://hermes-api-alt.dab-octatonic.ts.net:8443";
              # The alt backend holds 9120, so the alt Webapp takes 9122. The enabled
              # flag inherits from the main config.
              webapp.port = 9122;
              webapp.public_url = "https://hermes-webapp-alt.dab-octatonic.ts.net";
              # The alt tenant shares the main hindsight instance. The bank id
              # keeps the tenants' memories separate.
              plugins.entries.hindsight.settings = {
                mode = "local_external";
                api_url = "http://127.0.0.1:18888";
                bank_id = "hermes-alt";
              };
            };
        configFile = null;
        extraPythonPackages = [ ];
        extraDependencyGroups = [ ];
        environmentFiles = [ config.age.secrets."hermes-env-alt".path ];
      };
      altConfigFiles = altCommon.mkConfigFiles {
        inherit pkgs;
        cfg = altAgentCfg;
        workingDirectory = "${altStateDir}/workspace";
      };
      altEnvScript = altCommon.mkEnvScript {
        inherit pkgs;
        environment = altEnvironment;
      };
      # comma resolves a bare command name from the nix-index database at
      # ~/.cache/nix-index/files. Each gateway sets HOME to its own state dir, so
      # link the database file into both state dirs. `packages.<system>.default`
      # is the nix-index binary; `nix-index-database` is the index itself.
      nixIndexDb =
        inputs.nix-index-database.packages.${pkgs.stdenv.hostPlatform.system}.nix-index-database;
    in
    {
      imports = [
        inputs.hermes-agent.nixosModules.default
        inputs.hermes-webui.nixosModules.default
      ];

      age.secrets."hermes-env" = {
        file = ../../secrets/hermes-env.age;
        mode = "0400";
      };
      age.secrets."hermes-trek-mcp-oauth" = {
        file = ../../secrets/hermes-trek-mcp-oauth.age;
        mode = "0400";
        owner = "agent";
      };
      # The dashboard backend accepts this as a bearer token. Without it the
      # backend mints a random token on every start, so only its own SPA can
      # authenticate a request. The backend opens this path itself through the
      # file: indirection, so — like the HUI+ secret — it belongs to agent.
      age.secrets."hermes-dashboard-session-token" = {
        file = ../../secrets/hermes-dashboard-session-token.age;
        mode = "0400";
        owner = "agent";
      };
      # The alt backend runs as hermes-alt and cannot read the agent-owned file,
      # so the alt tenant gets its own token.
      age.secrets."hermes-dashboard-session-token-alt" = {
        file = ../../secrets/hermes-dashboard-session-token-alt.age;
        mode = "0400";
        owner = "hermes-alt";
      };
      # The alt tenant reads its own credentials, so the two gateways never hold
      # one bot token at the same time.
      age.secrets."hermes-env-alt" = {
        file = ../../secrets/hermes-env-alt.age;
        mode = "0400";
      };
      # HUI+ plugin secrets. The plugin accepts only mode 0600 or 0640, so each
      # tenant owns one file. The matching bridge reads that same file.
      age.secrets."hui-plugin-secret" = {
        file = ../../secrets/hui-plugin-secret.age;
        mode = "0600";
        owner = "agent";
      };
      age.secrets."hui-plugin-secret-alt" = {
        file = ../../secrets/hui-plugin-secret-alt.age;
        mode = "0600";
        owner = "hermes-alt";
      };

      systemd.tmpfiles.rules = [
        # /var/lib/hermes stays reachable as a symlink to the new state dir.
        "L+ /var/lib/hermes - - - - /home/agent/hermes"
        "d /home/agent/hermes/.cache 0700 agent agent - -"
        "d /home/agent/hermes/.cache/nix-index 0700 agent agent - -"
        "L+ /home/agent/hermes/.cache/nix-index/files - - - - ${nixIndexDb}"
        "d /var/lib/hermes-alt/.cache 0700 hermes-alt hermes-alt - -"
        "d /var/lib/hermes-alt/.cache/nix-index 0700 hermes-alt hermes-alt - -"
        "L+ /var/lib/hermes-alt/.cache/nix-index/files - - - - ${nixIndexDb}"
        # Cron's default project venv is absent in sealed wheel installs.
        # Keep a stable interpreter path; tmpfiles updates it on deploy.
        "d /etc/hermes-cron/bin 0755 root root - -"
        "L+ /etc/hermes-cron/bin/python - - - - ${agentPackage.hermesVenv}/bin/python3"
      ];

      services.hermes-agent = {
        enable = true;
        package = agentPackage;
        # The agent account owns /home/agent and the NixConfig checkout, so the
        # gateway needs no ACL grant and no sudo wrapper to open a worktree.
        user = "agent";
        group = "agent";
        createUser = false;
        stateDir = "/home/agent/hermes";
        # pi for coding work, and the Hermes user skill that teaches it to call
        # pi as a subagent. See dendritic/packages/pi-local.nix.
        # ramsayDeploy holds the deploy scripts. See
        # dendritic/packages/ramsay-deploy.nix. git is on the PATH because the
        # deploy skill inspects the clone with plain git commands.
        # nix and comma reach any nixpkgs tool: `nix run nixpkgs#<pkg>` and
        # `comma <cmd>`. nix-daemon.socket is 0666, so an unprivileged unit can
        # use the daemon. The agent's install check names ripgrep, node, npm, and
        # ffmpeg. Without them every start warns "install out of sync".
        extraPackages = [
          pkgs.piLocal
          pkgs.ramsayDeploy
          pkgs.git
          pkgs.nix
          pkgs.comma
          pkgs.ripgrep
          pkgs.nodejs
          pkgs.ffmpeg
          # bladebro needs a Chrome/Chromium binary on the service PATH.
          pkgs.chromium
          pkgs.bloodBrowser
          # Hermes Bot Desktop (the Screen feature) needs Xvnc plus the Xfce core
          # components on the service PATH.
          pkgs.tigervnc
          pkgs.xfwm4
          pkgs.xfce4-panel
          pkgs.xfdesktop
          pkgs.xfce4-settings
          pkgs.dbus
          pkgs.xauth
          pkgs.xset
          pkgs.xsetroot
          pkgs.xdpyinfo
          pkgs.xprop
          pkgs.setxkbmap
        ];
        # types.package takes a derivation or a top-level store path. The nested
        # vendor path fails that check, and its builtins.path form trips
        # parseDrvName on newer Nix, so the plugin dir ships as a small
        # derivation. Hermes links it as plugins/nix-managed-<name>.
        extraPlugins = [
          # plugin.yaml names this plugin hermes-ui-plus. The npm bridge package
          # ships no plugin dir, so the source comes from the vendored repo.
          (pkgs.stdenv.mkDerivation {
            pname = "hermes-ui-plus";
            version = "0.3.0";
            src = ../../vendor/robbyczgw-cla/hermes-ui-plus/hermes-plugin/hermes_ui_plus;
            dontUnpack = true;
            installPhase = ''
              runHook preInstall
              mkdir -p $out
              cp -r --no-preserve=mode $src/. $out/
              runHook postInstall
            '';
          })
          # vcc: deterministic no-LLM compaction (port of pi-vcc). Only the
          # plugin files ship. The Nix build reports Hermes 0.0.0, so the
          # upstream requires_hermes gate must be stripped or the host skips
          # the plugin.
          (pkgs.stdenv.mkDerivation {
            pname = "hermes-vcc-engine";
            version = "0.6.2";
            src = pkgs.fetchurl {
              url = "https://github.com/danbiocchi/hermes-vcc-engine/archive/refs/tags/v0.6.2.tar.gz";
              hash = "sha256-XNvmuJK8tDIUt3yzx7RJBIxoNdLS7CikHDy1XQVBdKI=";
            };
            sourceRoot = "hermes-vcc-engine-0.6.2";
            dontConfigure = true;
            dontBuild = true;
            installPhase = ''
              runHook preInstall
              mkdir -p $out
              cp -r --no-preserve=mode __init__.py plugin.yaml vcc $out/
              sed -i '/requires_hermes/d' $out/plugin.yaml
              runHook postInstall
            '';
          })
          # hermes-genui: generative-UI boards (charts, tables, plans) drawn in Desktop.
          # Binding above: the desktop half must stay in the store path for the
          # staging service. Tests, evals and the web source stay out.
          hermesGenuiPlugin
          # kanban-empowered: structured asks, escalation and a Desktop dashboard for the
          # kanban fleet. Telegram is not configured, so its reminder sends stay dormant.
          # Runtime files only; docs/ and tests/ stay out of the store path.
          kanbanEmpoweredPlugin
          # hindsight: long-term memory provider (knowledge graph, entity
          # resolution). Only the Hermes integration files ship. The repo server,
          # docs and tests stay out of the store path.
          hindsightPlugin
          heraldPushPlugin
          nextPromptPlugin
          afterthoughtPlugin
          webBloodPlugin
          browserBloodPlugin
        ];
        # pi, deploy and nixconfig-worktree are runtime artifacts owned by the
        # curator; the repo no longer ships them. The HUI+ skill and the
        # writing-for-agents skill are seeded.
        hermesHomeFiles = hermesUiSkillFiles // {
          "github-release-repos.txt" = githubReleaseRepos;
          "skills/writing-for-agents/SKILL.md" = ./hermes-skills/writing-for-agents/SKILL.md;
          "skills/writing-for-agents/SKILL-MECHANICS.md" =
            ./hermes-skills/writing-for-agents/SKILL-MECHANICS.md;
          "skills/version-bump/SKILL.md" = ./hermes-skills/version-bump/SKILL.md;
        };
        # bladebro MCP browser driver; merged into config.yaml's mcp_servers.
        # See dendritic/packages/bladebro.nix.
        mcpServers.bladebro = {
          command = "${pkgs.bladebro}/bin/bladebro";
          args = [ "mcp" ];
        };
        mcpServers.trek = {
          command = "npx";
          args = [
            "-y"
            "mcp-remote"
            "https://trek.dab-octatonic.ts.net/mcp"
            "--client-credentials"
            "--static-oauth-client-info"
            "@${config.age.secrets."hermes-trek-mcp-oauth".path}"
          ];
        };
        settings = {
          # The deploy gate. `manual` asks the owner on every flagged call, and
          # the mode stays here so the agent cannot reach the bypass keys.
          # `off` and YOLO return approved before the gate in tools/approval.py.
          approvals = {
            mode = "manual";
            timeout = 300;
            unattended_mode = "deny";
            cron_mode = "deny";
            single_query_mode = "deny";
            # A raw root route must never reach a prompt. These match before
            # YOLO and before `mode: off`. The sudoers wrapper is the only path.
            deny = [
              "*nh os switch*"
              "*nh os boot*"
              "*nixos-rebuild*"
              "*sudo -i*"
              "*sudo -s*"
              "*sudo su*"
            ];
          };
          security.approval = {
            transport = "builtin";
            transport_fallback = "deny";
          };
          # The gate: block any call that names the switch wrapper unless a
          # live approval token exists. Hermes drops the `approve` directive in
          # its exec worker, so `block` is the only directive that holds.
          # `fail_closed` blocks the call when the hook crashes or times out.
          hooks_auto_accept = true;
          hooks.pre_tool_call = [
            {
              matcher = "terminal|execute_code";
              command = "${pkgs.ramsayDeploy}/bin/ramsay-gate";
              timeout = 15;
              fail_closed = true;
            }
          ];
          # Pin equals Crucible --ctx (262144), so the window matches the engine.
          # compression.threshold_tokens below is the real trigger dial: the
          # trigger is min(0.75 * pin, threshold_tokens), and the cap only
          # lowers it. Keep the cap near 0.73 * 262144. The local estimator
          # counts utf8_bytes/4 and under-counts the tokenizer, so a pin
          # sized trigger overflowed first: 132k-token 400s on media-man.
          model = {
            provider = "custom";
            default = "nemochonk";
            base_url = localBaseUrl;
            default_headers = {
              "X-Kiln-Client" = "hermes";
            };
            context_length = 262144;
            supports_vision = true;
          };
          # `hermes tools` and the webapp Capabilities toggle both write
          # `platform_toolsets.cli`; `tui_gateway/agent_factory.py::_load_enabled_toolsets`
          # reads that key for every desktop and TUI session. `kanban` sits in
          # `_DEFAULT_OFF_TOOLSETS`, so an absent `cli` row reads it off and a UI
          # toggle lands in config.yaml, which this module rewrites on each switch.
          platform_toolsets.cli = [
            "hermes-cli"
            "kanban"
          ];
          platform_toolsets.api_server = [
            "hermes-api-server"
            "kanban"
          ];
          # The Qwen3-ASR server accepts only RIFF WAV, and the `openai` provider
          # uploads the webui's webm blob untouched — its m4a recovery is rejected too.
          # The local provider normalizes any input to WAV before running the command,
          # so it is the only path this server accepts. The command lives in the
          # environment (HERMES_LOCAL_STT_COMMAND), not here.
          stt = {
            enabled = true;
            provider = "local";
            language = "en";
          };
          # client-direct voice hands remote clients the loopback ASR URL, so
          # every client transcribes through the gateway relay instead.
          voice.client_direct = false;
          # The wake-word engine lives in a separate lazy-install venv, and NixOS
          # disables lazy installs, so every GUI connect logs a listener failure
          # while this key stays on. The headless host has no microphone to arm.
          wake_word.enabled = false;
          # Bundled skills this host cannot use. A disabled name also refuses
          # skill_view, so the list keeps every skill the sessions load plus
          # computer-use, pdf, blocked-page-recovery, the software-development set.
          # The platform filter already drops the macos-only apple/* rows, so they
          # stay unlisted.
          skills.disabled = [
            "arxiv"
            "architecture-diagram"
            "ascii-video"
            "baoyu-infographic"
            "claude-code"
            "claude-design"
            "codex"
            "competitor-news-monitor"
            "document-to-action-items"
            "email-inbox-triage"
            "google-workspace"
            "grounded-citations"
            "himalaya"
            "humanizer"
            "manim-video"
            "maps"
            "meeting-action-items"
            "microsoft-office"
            "obsidian"
            "p5js"
            "popular-web-designs"
            "product-price-monitor"
            "songwriting-and-ai-music"
            "teams-meeting-pipeline"
            "weekly-review-planning"
            "xurl"
            "youtube-content"
          ];
          # The active context engine. vcc (hermes-vcc-engine) replaces the
          # built-in ContextCompressor with deterministic no-LLM compaction;
          # it subclasses the built-in, so the compression.* keys below apply.
          context.engine = "vcc";
          web.extract_backend = "blood";
          browser.cloud_provider = "blood";
          # extraPlugins installs the plugin dir, and the webui shows it Disabled
          # until its name joins this list. `hermes plugins enable` writes the same
          # key into config.yaml.
          plugins.enabled = [
            "hermes-vcc-engine"
            "hermes-ui-plus"
            "hermes-genui"
            "kanban-empowered"
            "hindsight"
            "herald-push"
            "next-prompt"
            "afterthought"
            "web-blood"
            "browser-blood"
          ];
          # HUI+ settings. The main gateway keeps port 8646, and the bridge points
          # at the same agenix secret. expose_memory lets paired devices read
          # MEMORY.md and USER.md.
          plugins.entries.hermes-ui-plus.settings = {
            server.port = 8646;
            server.secret_file = config.age.secrets."hui-plugin-secret".path;
            library.expose_memory = true;
          };
          # Hindsight memory. mode local_external points at the loopback
          # container, and bank hermes-main holds this tenant's memories.
          # Hindsight is the only memory backend. The built-in MEMORY.md and
          # USER.md stores stay off, because they let the background
          # self-improvement review stage memory edits for approval and post
          # a banner. Without the stores, the gate never fires.
          memory.provider = "hindsight";
          memory.memory_enabled = false;
          memory.user_profile_enabled = false;
          plugins.entries.hindsight.settings = {
            mode = "local_external";
            api_url = "http://127.0.0.1:18888";
            bank_id = "hermes-main";
          };
          # Built-in compressor tuning. A sub-512K window floors threshold at
          # 0.75 and never raises it, so threshold_tokens is the only dial that
          # moves the trigger down. Compaction fires at 192512 tokens here, which
          # leaves 1.36x of estimator margin under the 262144 ceiling.
          # protect_first_n = 0
          # keeps only the system prompt plus the rolling summary, and three real
          # user turns stay verbatim so bulky tool output cannot evict them.
          compression = {
            enabled = true;
            threshold = 0.75;
            threshold_tokens = 192512;
            min_tail_user_messages = 3;
            protect_first_n = 0;
            hygiene_max_turn_hold_seconds = 300;
            proactive_prune_tokens = 96000;
          };
          # The summariser inherits the resident model (provider "auto"), so
          # llama-swap never swaps for a compaction call. context_length pins the
          # real 262144 window instead of the 200000 default, which is what sizes
          # the summary. The 300s timeout covers a local model's latency.
          auxiliary.compression = {
            provider = "auto";
            model = "";
            base_url = "";
            context_length = 262144;
            timeout = 300;
          };
          # The webui reads this from the same config.yaml. Without it the
          # Dashboard link points at the loopback probe URL.
          webui.dashboard = {
            enabled = "always";
            url = "https://hermes-api.dab-octatonic.ts.net:8443";
          };
          # The Desktop workspace the gateway serves. The upstream default 9120
          # belongs to the alt backend, so main takes 9121 and host stays on
          # loopback.
          webapp = {
            enabled = true;
            port = 9121;
            public_url = "https://hermes-webapp.dab-octatonic.ts.net";
          };
          # Every id below is on the llama-swap /v1/models list. The aliases
          # let a running session switch with /model <name>.
          model_aliases = {
            nemochonk = {
              model = "nemochonk";
              provider = "custom";
              base_url = localBaseUrl;
            };
          };
          platforms.webhook.enabled = false;
        };
        environment = {
          API_SERVER_ENABLED = "true";
          API_SERVER_HOST = "0.0.0.0";
          # The API server answers 403 to any request that carries an Origin
          # header while this list stays empty.
          API_SERVER_CORS_ORIGINS = "https://hermes-api.dab-octatonic.ts.net,https://ramsay.dab-octatonic.ts.net";
          # The dashboard accepts this as a bearer token for /api/fs/download.
          # The file: form keeps the token itself out of the environment.
          HERMES_DASHBOARD_SESSION_TOKEN = "file:${config.age.secrets."hermes-dashboard-session-token".path}";
          HERMES_LOCAL_STT_COMMAND = "${qwenAsrSttScript} {input_path} {output_dir}";
        };
        environmentFiles = [
          config.age.secrets."hermes-env".path
        ];
        # A non-loopback dashboard bind refuses to start without a registered
        # auth provider. The bundled basic plugin registers once its
        # credentials reach $HERMES_HOME/.env from the secret below.
        # A 0.0.0.0 bind makes the Host guard accept every name, so the
        # dashboard works on the MagicDNS name and through a proxy.
        # "serve" sets HERMES_SERVE_HEADLESS=1 and never serves the browser
        # SPA. "dashboard" is serve plus the SPA, and keeps /api/ws.
        backend = {
          mode = "dashboard";
          host = "0.0.0.0";
          port = 9119;
        };
      };

      # Hindsight memory: one hindsight instance serves both tenants on
      # 18888/19999. Banks hermes-main and hermes-alt separate the tenants.
      # The retired alt instance's volume is cleaned up by the oneshot below.
      # A named volume holds the embedded Postgres cluster. A host bind mount
      # fails the image rootless UID check, so the volumes stay named.
      # The container runs on the host network: the bridge netns cannot
      # resolve the tailnet-only inference host (public DNS returns
      # NXDOMAIN for *.ts.net), while the host resolves it fine.
      # HINDSIGHT_API_PORT/HINDSIGHT_CP_PORT keep the host-side ports
      # 18888/19999 that both tenants' plugin configs reference. The API
      # therefore binds 0.0.0.0 instead of loopback-only; the host is a
      # firewalled tailnet host.
      virtualisation.oci-containers.containers.hindsight = {
        image = "images.hindsight.ai/hindsight:1.4.1";
        autoStart = true;
        # Host netns: the -p mappings are moot, the port env knobs below set
        # the host-side ports instead.
        extraOptions = [
          "--network"
          "host"
        ];
        environment = {
          HINDSIGHT_API_LLM_PROVIDER = "openai";
          # The key is only needed for an external/embedded provider; the
          # local model comes over the tailnet and needs no key.
          HINDSIGHT_API_LLM_API_KEY = "not-needed";
          # Direct gateway model ids omit the llama-swap peer prefix.
          HINDSIGHT_API_LLM_MODEL = "nemochonk";
          # Direct to the Kiln gateway: llama-swap aborts header waits at 60 s.
          HINDSIGHT_API_LLM_BASE_URL = "http://127.0.0.1:8000/v1";
          HINDSIGHT_API_LLM_STREAM = "true";
          HINDSIGHT_API_LLM_DEFAULT_HEADERS = builtins.toJSON { "X-Kiln-Client" = "hindsight"; };
          # Long retain prompts finish, and one retain call cannot fill all slots.
          HINDSIGHT_API_RETAIN_LLM_TIMEOUT = "600";
          HINDSIGHT_API_RETAIN_LLM_MAX_CONCURRENT = "1";
          # Consolidation exceeds the 120 s default and one call cannot fill slots.
          HINDSIGHT_API_CONSOLIDATION_LLM_TIMEOUT = "600";
          HINDSIGHT_API_CONSOLIDATION_LLM_MAX_CONCURRENT = "1";
          # Cap consolidation output tokens.
          HINDSIGHT_API_CONSOLIDATION_MAX_COMPLETION_TOKENS = "8192";
          # Limit reasoning effort for structured consolidation.
          HINDSIGHT_API_CONSOLIDATION_LLM_REASONING_EFFORT = "none";
          # Use smaller consolidation batches.
          HINDSIGHT_API_CONSOLIDATION_LLM_BATCH_SIZE = "2";
          HINDSIGHT_API_PORT = "18888";
          HINDSIGHT_CP_PORT = "19999";
          # The control plane defaults to http://localhost:8888 for the
          # dataplane; follow the API port above.
          HINDSIGHT_CP_DATAPLANE_API_URL = "http://127.0.0.1:18888";
        };
        volumes = [
          "hindsight-data:/home/hindsight/.pg0"
          "${hindsightStreamFiles}/hindsight-api-slim/hindsight_api/config.py:/app/api/hindsight_api/config.py:ro"
          "${hindsightStreamFiles}/hindsight-api-slim/hindsight_api/engine/providers/openai_compatible_llm.py:/app/api/hindsight_api/engine/providers/openai_compatible_llm.py:ro"
        ];
      };

      # The gateway reads config.yaml once at start. The module writes that file
      # in an activation script, and the unit text stays the same, so NixOS keeps
      # the old process running. Restart on any settings change.
      systemd.services.hermes-agent.restartTriggers = [
        (builtins.hashString "sha256" (builtins.toJSON config.services.hermes-agent.settings))
      ];

      # The approval pane runs sudo ramsay-deploy-approve. NoNewPrivileges
      # blocks the setuid escalation, so the agent gateway keeps it off.
      systemd.services.hermes-agent.serviceConfig.NoNewPrivileges = lib.mkForce false;

      # `hermes gateway` exits 75 (TEMPFAIL) when another host gateway
      # already serves the profile — upstream retries it on purpose, but
      # a stray `gateway run --idle-exit` from a kanban worker scope held
      # the host since Oct 30 and the unit spun every 5s (restart counter
      # 92+). Park on 75 instead of retrying: after a reboot the unit owns
      # the host cleanly, and real failures still restart it.
      services.hermes-agent.restart = "on-failure";
      systemd.services.hermes-agent.serviceConfig.SuccessExitStatus = [ 75 ];

      # Stage the desktop halves (built plugin.js + package marker) of the
      # nix-managed plugins for the webapp: the browser bridge reads them from
      # desktop-plugins/, and genui's ::blocks renderer lives in that half.
      # Done here instead of via the webapp's reconcile
      # (hermes_cli/desktop_plugin_halves.py): copytree preserves the store's
      # 0555 dir mode on the staging copy, so writing the .hermes-package.json
      # marker fails EACCES (upstream bug) and reconcile adopts nothing.
      systemd.services.hermes-main-desktop-plugins = {
        description = "Stage the nix-managed plugins' desktop halves for the webapp";
        wantedBy = [ "multi-user.target" ];
        before = [ "hermes-webui.service" ];
        path = [ pkgs.coreutils ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        restartTriggers = [
          kanbanEmpoweredPlugin
          hermesGenuiPlugin
          nextPromptPlugin
        ];
        script = ''
          stage() {
            local name=$1 src=$2 version=$3
            local dst=/home/agent/hermes/.hermes/desktop-plugins/$name
            mkdir -p "$dst"
            install -m 0644 "$src" "$dst/plugin.js"
            printf '{\n  "package": "%s",\n  "version": "%s",\n  "source": "/home/agent/hermes/.hermes/plugins/%s/desktop",\n  "sourceMtimeMs": %s,\n  "linked": true\n}\n' \
              "$name" "$version" "$name" "$(( $(stat -c %Y "$src") * 1000 ))" > "$dst/.hermes-package.json"
            chown agent:agent "$dst" "$dst/plugin.js" "$dst/.hermes-package.json"
          }
          stage nix-managed-kanban-empowered ${kanbanEmpoweredPlugin}/desktop/plugin.js ${kanbanEmpoweredPlugin.version}
          stage nix-managed-hermes-genui ${hermesGenuiPlugin}/desktop/plugin.js ${hermesGenuiPlugin.version}
          stage nix-managed-next-prompt ${nextPromptPlugin}/desktop/plugin.js ${nextPromptPlugin.version}
        '';
      };

      systemd.services.hermes-profile-plugins = {
        description = "Reconcile Nix-managed plugins in all Hermes profiles";
        wantedBy = [ "multi-user.target" ];
        before = [
          "hermes-agent.service"
          "hermes-backend.service"
          "hermes-webui.service"
        ];
        path = [ pkgs.coreutils ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = "agent";
          Group = "agent";
        };
        restartTriggers = config.services.hermes-agent.extraPlugins;
        script = ''
          for profile_dir in /home/agent/hermes/.hermes/profiles/*; do
            [ -d "$profile_dir" ] || continue
            plugins_dir="$profile_dir/plugins"
            mkdir -p "$plugins_dir"
            ${lib.concatMapStringsSep "\n" (plugin: ''
              link="$plugins_dir/nix-managed-${lib.getName plugin}"
              if [ -L "$link" ]; then
                case "$(readlink "$link")" in
                  /nix/store/*) ln -sfn "${plugin}" "$link" ;;
                esac
              elif [ ! -e "$link" ]; then
                ln -s "${plugin}" "$link"
              fi
            '') config.services.hermes-agent.extraPlugins}
          done
        '';
      };

      systemd.paths.hermes-profile-plugins = {
        wantedBy = [ "multi-user.target" ];
        pathConfig = {
          PathModified = "/home/agent/hermes/.hermes/profiles";
          Unit = "hermes-profile-plugins.service";
        };
      };

      # The agent account runs these wrappers directly. The agent's sudo rules
      # in hosts/Ramsay.nix cover them with a password prompt, and the
      # root-owned token keeps the gate honest. The NixConfig mirror and clone
      # go away with the hermes user: the deploy scripts now read
      # /home/agent/NixConfig, the one checkout.
      # agentPackage ships the hermes CLI (same package the gateway unit runs) on the system PATH.
      environment.systemPackages = [
        pkgs.createWorktree
        pkgs.ramsayDeploy
        agentPackage
      ];

      services.hermes-webui = {
        enable = true;
        user = "agent";
        group = "agent";
        host = "127.0.0.1";
        hermesHome = "${config.services.hermes-agent.stateDir}/.hermes";
        agent.package = agentPackage;
        environmentFiles = [ config.age.secrets."hermes-env".path ];
        # The webui venv ships no `gateway` Python package, so its agent health
        # probe finds no local signal and shows "Gateway not configured". An
        # explicit API URL switches the probe to HTTP against this gateway.
        extraEnvironment = {
          HERMES_API_URL = "http://127.0.0.1:8642";
        };
      };

      # The alt tenant owns its own user and root. The agent account holds
      # /home/agent/hermes at 2770, so a file there stays unreadable for
      # hermes-alt, and a file in /var/lib/hermes-alt stays unreadable for agent.
      users.groups.hermes-alt = { };
      users.users.hermes-alt = {
        isSystemUser = true;
        group = "hermes-alt";
        home = altStateDir;
        createHome = true;
        homeMode = "0700";
        shell = pkgs.bashInteractive;
        # The gateway dispatches cron through `systemd-run --user`, which needs a
        # user manager for this uid.
        linger = true;
      };

      # The module builds config.yaml and .env only for the single stateDir, so
      # this unit seeds the alt profile home from the same Nix sources.
      systemd.services.hermes-alt-home = {
        description = "Seed the alt Hermes profile home";
        wantedBy = [ "multi-user.target" ];
        before = [
          "hermes-agent-alt.service"
          "hermes-webui-alt.service"
        ];
        path = [
          pkgs.coreutils
          pkgs.systemd
        ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          root=${altStateDir}
          home=${altProfileHome}
          mkdir -p "$root" "$root/.hermes" "$home" "$root/workspace" "$root/webui"
          # One-time migration of the old profiles/private home (runs as root).
          old="$home/profiles/private"
          if [ -d "$old" ]; then
            echo "hermes-alt-home: migrating $old -> $home"
            # Audit trail into the journal (the agent account cannot read the
            # alt root directly, so this is the only way anyone sees the merge).
            ls -la "$old"
            du -sh "$old"/* "$old"/.[!.]* 2>/dev/null || true
            systemctl stop --quiet hermes-agent-alt hermes-webui-alt hermes-ui-bridge-alt || true
            for item in "$old"/* "$old"/.[!.]*; do
              [ -e "$item" ] || continue
              base=$(basename "$item")
              case "$base" in config.yaml|.env) continue ;; esac  # reinstalled below
              if [ -e "$home/$base" ]; then
                if [ -d "$item" ]; then
                  cp -a "$item/." "$home/$base/" || cp -a "$item" "$home/"
                else
                  cp -a "$item" "$home/$base.new" && mv -f "$home/$base.new" "$home/$base"
                fi
              else
                mv "$item" "$home/"
              fi
            done
            rm -rf "$old"
            rmdir "$home/profiles" 2>/dev/null || true
            systemctl try-restart --quiet hermes-agent-alt hermes-webui-alt hermes-ui-bridge-alt || true
          fi
          for d in cron sessions logs memories plugins; do
            mkdir -p "$home/$d"
          done
          # The alt config mirrors main's settings (context.engine: vcc).
          # Link main's full extraPlugins set as nix-managed-<name> so every
          # plugin the mirrored config enables exists in this home.
          # Remove old store links so version bumps do not leave duplicates.
          for link in "$home/plugins"/nix-managed-*; do
            [ -L "$link" ] || continue
            rm "$link"
          done
          ${lib.concatMapStringsSep "\n" (plugin: ''
            ln -sfn "${plugin}" "$home/plugins/nix-managed-${lib.getName plugin}"
          '') config.services.hermes-agent.extraPlugins}
          # The HUI+ skill ships inside the bridge package, so link the store dir.
          mkdir -p "$home/skills"
          ln -sfn ${hermesUiSkillDir} "$home/skills/hermes-ui"
          # Hindsight availability gate: without this file the provider falls
          # back to mode=cloud and reports unavailable, costing the alt
          # profile all hindsight tools. Bank hermes-alt serves this tenant.
          mkdir -p "$home/hindsight"
          cat <<'EOF' > "$home/hindsight/config.json"
          {"mode":"local_external","api_url":"http://127.0.0.1:18888","bank_id":"hermes-alt"}
          EOF
          chown -R hermes-alt:hermes-alt "$root"
          chmod 700 "$root" "$root/.hermes" "$home"
          install -o hermes-alt -g hermes-alt -m 0640 -D \
            ${altConfigFiles.effective} "$home/config.yaml"
          ${altEnvScript} "$home/.env" 0640 ${config.age.secrets."hermes-env-alt".path}
          chown hermes-alt:hermes-alt "$home/.env"
        '';
      };

      # The alt gateway. The profile marks itself standalone, so host_attach.py
      # lets it coexist with the multiplexing gateway on the main user.
      systemd.services.hermes-agent-alt = {
        description = "Hermes Agent Gateway (alt profile)";
        wantedBy = [ "multi-user.target" ];
        after = [
          "network-online.target"
          "linger-users.service"
          "hermes-alt-home.service"
        ];
        wants = [
          "network-online.target"
          "linger-users.service"
        ];
        unitConfig.Requires = [ "hermes-alt-home.service" ];
        restartTriggers = [
          (builtins.hashString "sha256" (builtins.toJSON altAgentCfg.settings))
        ];
        path = [
          agentPackage
          pkgs.bash
          pkgs.coreutils
          pkgs.git
          pkgs.nix
          pkgs.comma
          # bladebro MCP needs a Chrome/Chromium binary on the PATH.
          pkgs.chromium
          pkgs.bloodBrowser
          # Hermes Bot Desktop (the Screen feature) needs Xvnc plus the Xfce core
          # components on the service PATH.
          pkgs.tigervnc
          pkgs.xfwm4
          pkgs.xfce4-panel
          pkgs.xfdesktop
          pkgs.xfce4-settings
          pkgs.dbus
          pkgs.xauth
          pkgs.xset
          pkgs.xsetroot
          pkgs.xdpyinfo
          pkgs.xprop
          pkgs.setxkbmap
        ];
        environment = {
          HOME = altStateDir;
          HERMES_HOME = altProfileHome;
          HERMES_MANAGED = "true";
        };
        # loginctl returns before user@<uid>.service finishes, and the gateway
        # resolves the user bus once at startup. Bounded and non-fatal.
        preStart = ''
          for _ in $(seq 1 50); do
            [ -S "/run/user/$(id -u)/bus" ] && break
            sleep 0.2
          done
        '';
        serviceConfig = {
          User = "hermes-alt";
          Group = "hermes-alt";
          WorkingDirectory = "${altStateDir}/workspace";
          ExecStart = "${agentPackage}/bin/hermes gateway";
          Restart = "always";
          RestartSec = 5;
          UMask = "0007";
          # Same reason as the main gateway override above.
          NoNewPrivileges = false;
          ProtectSystem = "strict";
          ProtectHome = false;
          ReadWritePaths = [
            altStateDir
            "${altStateDir}/workspace"
          ];
          PrivateTmp = true;
        };
      };

      # The alt backend. The module builds one backend unit, so this unit copies
      # the generated shape with the alt user, the alt home, and port 9120. The
      # 0.0.0.0 bind keeps the Host guard open for the MagicDNS name, the same
      # reason the main backend binds 0.0.0.0.
      systemd.services.hermes-backend-alt = {
        description = "Hermes Agent web dashboard and desktop backend (alt profile)";
        after = [
          "network-online.target"
          "hermes-agent-alt.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        unitConfig.Requires = [ "hermes-agent-alt.service" ];
        path = [
          agentPackage
          pkgs.bash
          pkgs.coreutils
          pkgs.git
          pkgs.nix
          pkgs.comma
          # bladebro MCP needs a Chrome/Chromium binary on the PATH.
          pkgs.chromium
          pkgs.bloodBrowser
          # Hermes Bot Desktop (the Screen feature) needs Xvnc plus the Xfce core
          # components on the service PATH.
          pkgs.tigervnc
          pkgs.xfwm4
          pkgs.xfce4-panel
          pkgs.xfdesktop
          pkgs.xfce4-settings
          pkgs.dbus
          pkgs.xauth
          pkgs.xset
          pkgs.xsetroot
          pkgs.xdpyinfo
          pkgs.xprop
          pkgs.setxkbmap
        ];
        environment = {
          HOME = altStateDir;
          HERMES_HOME = altProfileHome;
          HERMES_MANAGED = "true";
        };
        serviceConfig = {
          User = "hermes-alt";
          Group = "hermes-alt";
          WorkingDirectory = "${altStateDir}/workspace";
          ExecStart = "${agentPackage}/bin/hermes dashboard --host 0.0.0.0 --port 9120 --no-open";
          Restart = "always";
          RestartSec = 5;
          UMask = "0007";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = false;
          ReadWritePaths = [
            altStateDir
            "${altStateDir}/workspace"
          ];
          PrivateTmp = true;
        };
      };

      # The alt webui. HERMES_HOME points at the alt DEFAULT home, so profile
      # isolation never engages: HERMES_WEBUI_ISOLATED_PROFILE only gates
      # isolation for */profiles/<name> homes. Cookie names differ from the
      # first instance because browsers key cookies by host, not port, so both
      # ports on one host share a cookie jar.
      systemd.services.hermes-webui-alt = {
        description = "Hermes Web UI (alt profile)";
        after = [
          "network-online.target"
          "hermes-agent-alt.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        unitConfig.Requires = [ "hermes-agent-alt.service" ];
        serviceConfig = {
          Type = "simple";
          User = "hermes-alt";
          Group = "hermes-alt";
          ExecStart = "${config.services.hermes-webui.package}/bin/hermes-webui";
          Restart = "on-failure";
          Environment = [
            "HERMES_WEBUI_HOST=127.0.0.1"
            "HERMES_WEBUI_PORT=8788"
            "HERMES_WEBUI_STATE_DIR=${altStateDir}/webui"
            "HERMES_HOME=${altProfileHome}"
            "HERMES_WEBUI_DEFAULT_WORKSPACE=${altStateDir}/workspace"
            "HERMES_WEBUI_COOKIE_NAME=hermes_webui_alt_session"
            "HERMES_WEBUI_PROFILE_COOKIE_NAME=hermes_profile_alt"
            "HERMES_WEBUI_PYTHON=${agentPackage.passthru.hermesVenv}/bin/python3"
            "HERMES_API_URL=http://127.0.0.1:8643"
          ];
          EnvironmentFile = [ config.age.secrets."hermes-env-alt".path ];
          UMask = "0077";
        };
      };

      # The HUI+ bridge is the companion of the Hermes UI+ app. It proxies the
      # Hermes API, so the API key never leaves the host, serves the web bundle,
      # and keeps its own token and state in BRIDGE_STATE_DIR. The bridge reads
      # HERMES_API_KEY, while the secret exports API_SERVER_KEY, so ExecStart
      # copies the value into the name the bridge reads.
      systemd.services.hermes-ui-bridge = {
        description = "Hermes UI+ bridge (main)";
        after = [
          "network-online.target"
          "hermes-agent.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        unitConfig.Requires = [ "hermes-agent.service" ];
        serviceConfig = {
          Type = "simple";
          User = "agent";
          Group = "agent";
          Restart = "on-failure";
          RestartSec = 5;
          UMask = "0077";
          Environment = [
            "HERMES_BASE_URL=http://127.0.0.1:8642"
            "HERMES_HOME=/home/agent/hermes/.hermes"
            "BRIDGE_PUBLIC_URL=https://hermes-bridge.dab-octatonic.ts.net"
            "BRIDGE_STATE_DIR=/home/agent/.local/state/hermes-ui-bridge"
            "BRIDGE_HERMES_PLUGIN_URL=http://127.0.0.1:8646"
            "BRIDGE_HERMES_PLUGIN_SECRET_FILE=${config.age.secrets."hui-plugin-secret".path}"
          ];
          EnvironmentFile = [ config.age.secrets."hermes-env".path ];
          ExecStart = "${pkgs.bash}/bin/bash -c 'HERMES_API_KEY=\"$API_SERVER_KEY\" exec ${pkgs.hermesUiPlusBridge}/bin/hermes-ui-plus-bridge --port 8792'";
        };
      };

      # The alt tenant runs its own bridge on 8791 against the alt API, so the two
      # HUI+ sessions stay separate. The alt secret holds its own API_SERVER_KEY.
      systemd.services.hermes-ui-bridge-alt = {
        description = "Hermes UI+ bridge (alt profile)";
        after = [
          "network-online.target"
          "hermes-agent-alt.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        unitConfig.Requires = [ "hermes-agent-alt.service" ];
        serviceConfig = {
          Type = "simple";
          User = "hermes-alt";
          Group = "hermes-alt";
          Restart = "on-failure";
          RestartSec = 5;
          UMask = "0077";
          Environment = [
            "HERMES_BASE_URL=http://127.0.0.1:8643"
            "HERMES_HOME=${altProfileHome}"
            "BRIDGE_PUBLIC_URL=https://hermes-bridge-alt.dab-octatonic.ts.net"
            "BRIDGE_STATE_DIR=/var/lib/hermes-alt/.local/state/hermes-ui-bridge"
            "BRIDGE_HERMES_PLUGIN_URL=http://127.0.0.1:8647"
            "BRIDGE_HERMES_PLUGIN_SECRET_FILE=${config.age.secrets."hui-plugin-secret-alt".path}"
          ];
          EnvironmentFile = [ config.age.secrets."hermes-env-alt".path ];
          ExecStart = "${pkgs.bash}/bin/bash -c 'HERMES_API_KEY=\"$API_SERVER_KEY\" exec ${pkgs.hermesUiPlusBridge}/bin/hermes-ui-plus-bridge --port 8791'";
        };
      };

      # HUI+ renders images over plain HTTP only: its loader rejects the ts.net
      # cert. tailscale serve --http=80 proxies here so port 80 serves files
      # while 443 keeps the TLS API.
      systemd.services.hermes-alt-static = {
        description = "Plain HTTP file server for the alt workspace";
        after = [ "hermes-alt-home.service" ];
        wants = [ "hermes-alt-home.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "simple";
          User = "hermes-alt";
          Group = "hermes-alt";
          ExecStart = "${pkgs.python3}/bin/python3 -m http.server ${toString altStaticPort} --bind 127.0.0.1 --directory ${altStateDir}/workspace";
          Restart = "on-failure";
          RestartSec = 5;
          NoNewPrivileges = true;
          ProtectSystem = "strict";
        };
      };

      # Hand tracked GitHub releases to the maintained Hermes session.
      systemd.services.hermes-release-poller = {
        description = "Poll tracked GitHub releases for the main tenant";
        after = [
          "network-online.target"
          "hermes-agent.service"
        ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          User = "agent";
          Group = "agent";
          StateDirectory = "hermes-release-poller";
          Environment = [
            "HERMES_HOME=/home/agent/hermes/.hermes"
            "HERMES_RELEASE_POLLER_REPOS_FILE=/home/agent/hermes/.hermes/github-release-repos.txt"
          ];
          ExecStart = "${pkgs.python3}/bin/python3 ${./hermes-release-poller.py}";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          PrivateTmp = true;
        };
      };

      systemd.timers.hermes-release-poller = {
        description = "Poll tracked GitHub releases every four hours";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 00/4:00:00";
          Persistent = true;
        };
      };

      dendritic.tailscaleServe.entries = [
        {
          service = "hermes-webui";
          https = 443;
          target = "127.0.0.1:8787";
        }
        {
          service = "hermes-webui-alt";
          https = 443;
          target = "127.0.0.1:8788";
        }
        {
          service = "hermes-api";
          https = 443;
          target = "127.0.0.1:8642";
        }
        # The app builds the dashboard URL from its one host field and a port.
        # Over HTTPS it reuses the gateway port, so the dashboard needs a
        # second HTTPS port on the same service. Set Dashboard Port to 8443.
        {
          service = "hermes-api";
          https = 8443;
          target = "127.0.0.1:9119";
        }
        {
          service = "hermes-api-alt";
          https = 443;
          target = "127.0.0.1:8643";
        }
        {
          service = "hermes-api-alt";
          https = 8443;
          target = "127.0.0.1:9120";
        }
        {
          service = "hermes-api-alt";
          http = 80;
          target = "127.0.0.1:${toString altStaticPort}";
        }
        {
          service = "hermes-bridge";
          https = 443;
          target = "127.0.0.1:8792";
        }
        {
          service = "hermes-bridge-alt";
          https = 443;
          target = "127.0.0.1:8791";
        }
        {
          service = "hermes-webapp";
          https = 443;
          target = "127.0.0.1:9121";
        }
        {
          service = "hermes-webapp-alt";
          https = 443;
          target = "127.0.0.1:9122";
        }
        {
          service = "hindsight";
          https = 443;
          target = "127.0.0.1:19999";
        }
      ];
      dendritic.tailscaleServe.after = [
        "hermes-webui.service"
        "hermes-webui-alt.service"
        "hermes-alt-static.service"
        "hermes-agent.service"
        "hermes-agent-alt.service"
        "hermes-backend.service"
        "hermes-backend-alt.service"
        "hermes-ui-bridge.service"
        "hermes-ui-bridge-alt.service"
        "podman-hindsight.service"
      ];
    };
}
