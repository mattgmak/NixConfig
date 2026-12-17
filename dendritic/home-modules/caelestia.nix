{ inputs, ... }:
{
  flake.homeModules.caelestia =
    {
      pkgs,
      lib,
      config,
      hostname,
      ...
    }:
    let
      system = pkgs.stdenv.hostPlatform.system;

      # Alt + . runs the newest notification's first action, like clicking its popup.
      # The shell exposes no IPC for this, so the handler is patched into Shortcuts.qml.
      patchedShell =
        (inputs.caelestia-shell.packages.${system}.with-cli.override {
          caelestia-cli = patchedCli;
        }).overrideAttrs
          (
            old: {
              patchPhase =
                (old.patchPhase or "")
                + ''
                  sed -i '$ s/^}$/\n    IpcHandler {\n        function invokeLatest(): void {\n            const l = Notifs.list\n            const n = l[l.length - 1]\n            if (n \&\& n.actions.length > 0)\n                n.actions[0].invoke()\n        }\n\n        target: "notifsAction"\n    }\n}/' modules/Shortcuts.qml
                '';
            }
          );

      # Workarounds for caelestia-dots/shell#2096: export the pretend version, and
      # send gpu-screen-recorder's output to DEVNULL. The recorder inherits the
      # shell's stderr pipe; when caelestia exits the pipe closes and the recorder
      # dies on SIGPIPE, so a UI recording stops after about two seconds.
      patchedCli =
        inputs.caelestia-shell.inputs.caelestia-cli.packages.${system}.default.overrideAttrs
          (old: {
            patchPhase = ''
              export SETUPTOOLS_SCM_PRETEND_VERSION=1
              f=$(grep -rlF "Popen([RECORDER" . --include='*.py' | head -1)
              [ -n "$f" ] && sed -i 's/str(recording_path)], start_new_session=True)/str(recording_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)/' "$f"
            '' + (old.patchPhase or "");
          });
    in
    {
      imports = [ inputs.caelestia-shell.homeManagerModules.default ];
      gtk.gtk4.theme.name = config.gtk.theme.name;
      # Icon theme managed by stylix.icons (shared with Qt via qt5ct/qt6ct).
      gtk.enable = true;

      programs = {
        caelestia = {
          cli = {
            # The shell wraps the CLI into its PATH, so the shell needs the patched copy too.
            package = patchedCli;
          };
        };
        caelestia = {
          enable = true;
          package = patchedShell;
          systemd.enable = false;
          settings = {
          appearance.font = {
          headline.family = "Iosevka Charon";
          title.family = "Iosevka Charon";
          body.family = "Iosevka Charon";
          label.family = "Iosevka Charon";
          clock = "Iosevka Charon";
          mono.family = "IosevkaTerm Nerd Font";
          workspaces = "IosevkaTerm Nerd Font";
          };
          bar = {
          workspaces = {
          activeLabel = " ";
          occupiedLabel = "  ";
          occupiedBg = true;
          label = "  ";
          };
          };
          services = {
          maxVolume = 1.5;
          # Temporary: the ip-api lookup is plain HTTP and returns the wrong city.
          # Revert when upstream fixes it (caelestia-dots/shell#2096).
          weatherLocation = "Hong Kong";
          };
          notifs = {
          actionOnClick = true;
          };
          osd = {
          enableMicrophone = true;
          };
          utilities = {
          toasts = {
          kbLayoutChanged = false;
          };
          };
          general = {
          apps = {
          terminal = [ "ghostty" ];
          audio = [
          "${
          (pkgs.writeShellApplication {
          name = "wiremix-term-audio";
          text = "ghostty -e wiremix-run";
          })
          }/bin/wiremix-term-audio"
          ];
          playback = [ "mpv" ];
          explorer = [
          "${
          (pkgs.writeShellApplication {
          name = "yazi-term-explorer";
          text = ''ghostty -e yazi "$@"'';
          })
          }/bin/yazi-term-explorer"
          ];
          };
          idle = {
          lockBeforeSleep = true;
          inhibitWhenAudio = true;
          timeouts = [
          {
          timeout = 600;
          idleAction = "lock";
          }
          {
          timeout = 900;
          idleAction = "dpms off";
          returnAction = "dpms on";
          }
          {
          timeout = 1800;
          idleAction = [
          "systemctl"
          "suspend"
          ];
          }
          ];
          };
          };
          };
          cli = {
          enable = true;
          settings = {
          theme.enableGtk = false;
          };
          };
        };
      };


      # Keep in sync with dendritic/home-modules/hyprland/hyprland.nix (deskyMonitors.secondary).
      xdg.configFile."caelestia/monitors/HDMI-A-5/shell.json" = lib.mkIf (hostname == "GoofyDesky") {
        text = builtins.toJSON {
          lock.enabled = false;
        };
      };

      home.file."Pictures/Wallpapers/wallpaper.jpg" = {
        source = ../nixos-modules/style/beautiful-mountains-landscape.jpg;
      };

      home.file.".config/swappy/config".source = ./caelestia/swappy-config;

      home.packages = with pkgs; [
        quickshell
        swappy
      ];
    };
}
