{
  inputs,
  self,
  withSystem,
  ...
}:
let
  hostname = self.constants.macMiniName;
  system = "aarch64-darwin";
in
{
  flake.darwinConfigurations.${hostname} = withSystem system (
    { config, ... }:
    inputs.nix-darwin.lib.darwinSystem {
      specialArgs = rec {
        inherit system;
        inherit inputs hostname;
        inherit (config) common-overlays common-nixpkgs-config;
        username = "mattgmak";
      };
      modules = [
        self.darwinModules.${hostname}
        self.nixConfig
        inputs.agenix.darwinModules.default
      ];
    }
  );

  flake.homeConfigurations.MacMini = {
    imports = with self.homeModules; [
      darwin-home
      mac-mini-home
      atuin
      zoxide
      zen-browser
      nushell
      zsh
      bash
      wezterm
      neovim
      starship
      yazi
      git
      delta
      gh
      direnv
      devenv
      lazygit
      ghostty
      pi-coding-agent
      carapace
      zellij
      tmux
      worktrunk
      gh-dash
      btop
      # bat
      nix-index-database
    ];
    stylix.targets.bat.enable = false;
    # btop clips disks that do not fit the box, so the APFS system volumes push
    # the external drive out of view. Filter takes full mountpoint paths only.
    programs.btop.settings.disks_filter = "exclude=/System/Volumes/VM /System/Volumes/Preboot /System/Volumes/Update /System/Volumes/xarts /System/Volumes/iSCPreboot /System/Volumes/Hardware /private/var/run/agenix.d";
  };

  flake.darwinModules.${hostname} =
    {
      pkgs,
      lib,
      config,
      hostname,
      username,
      common-overlays,
      common-nixpkgs-config,
      ...
    }:
    let
      # Compromised intermediate CA keys force two roots out of the trust store.
      # Each p11-kit entry opens with its alias line, so the filter cuts whole entries.
      cacertFiltered = pkgs.runCommand "cacert-filtered" { } ''
        src=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
        dest=$out/etc/ssl/certs/ca-bundle.crt
        install -d $out/etc/ssl/certs
        ${pkgs.gawk}/bin/awk '
          /^-----BEGIN/ { inblock = 1 }
          /^-----END/ { inblock = 0 }
          !inblock && /^[^ \t-]/ && $0 !~ /^(Trusted for:|Traditional PEM block omitted:)/ {
            drop = ($0 == "Comodo AAA Services root" || $0 == "emSign ECC Root CA - G3")
          }
          !drop { print }
        ' $src > $dest

        # Guard against an upstream alias rename, which would silence the filter.
        if ${pkgs.gnugrep}/bin/grep -qE '^(Comodo AAA Services root|emSign ECC Root CA - G3)$' $dest; then
          echo "filtered CA bundle still holds a revoked root" >&2
          exit 1
        fi
      '';
      caBundle = "${cacertFiltered}/etc/ssl/certs/ca-bundle.crt";
      # Homebrew ruby, python and uv trust the rustls/OpenSSL default store, so
      # each toolchain gets its own name for the filtered bundle.
      # Bun adds an env root to its own embedded store. Only the install bundle
      # marks the revoked roots as reject entries, so SSL_CERT_FILE keeps it.
      caEnv = {
        SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
        NIX_SSL_CERT_FILE = caBundle;
        CURL_CA_BUNDLE = caBundle;
        GIT_SSL_CAINFO = caBundle;
        REQUESTS_CA_BUNDLE = caBundle;
        CARGO_HTTP_CAINFO = caBundle;
        UV_SYSTEM_CERTS = "1";
      };
      # environment.variables reaches shells only, through /etc/static/zshenv.
      # GUI apps and launchd jobs read the launchd user domain, so seed that
      # domain once per login. Running apps keep the old env until relaunch.
      caEnvSetenv = pkgs.writeShellScript "ca-env-setenv" (
        lib.concatStrings (
          lib.mapAttrsToList (
            name: value: "/bin/launchctl setenv ${name} ${lib.escapeShellArg value}\n"
          ) caEnv
        )
      );
      # Apple ships its own /etc/ssl/cert.pem and it keeps both revoked roots.
      # This root job strips them at boot, then probes the advisory hosts.
      fixSslCertPem = pkgs.writeShellScript "fix-ssl-cert-pem" ''
        set -eu

        file=/etc/ssl/cert.pem
        aaa='CN=AAA Certificate Services'
        emsign='CN=emSign ECC Root CA - G3'
        grep=${pkgs.gnugrep}/bin/grep
        awk=${pkgs.gawk}/bin/awk

        [ -f "$file" ] && [ -r "$file" ] || exit 0

        if ! "$grep" -qF "$aaa" "$file" && ! "$grep" -qF "$emsign" "$file"; then
          echo "clean: $file holds no revoked root"
          exit 0
        fi

        blocks=$("$grep" -c '^-----BEGIN CERTIFICATE-----' "$file" || true)
        entries=$("$grep" -c '^=== ' "$file" || true)
        if [ "$blocks" -lt 100 ] || [ "$entries" -lt 100 ]; then
          echo "refuse: damaged $file, $blocks BEGIN blocks, $entries entries"
          exit 2
        fi

        stamp=$(date +%Y%m%d-%H%M%S)
        backup="$file.bak.$stamp"
        n=0
        while [ -e "$backup" ]; do
          n=$((n + 1))
          backup="$file.bak.$stamp-$n"
        done
        cp -p "$file" "$backup"
        echo "backup: $backup"

        tmp="$file.tmp.$$"
        # The advisory filter leaves the ### header of each cut entry behind, so
        # drop that header too. A rerun then finds no trace and reports clean.
        "$awk" '/^(###|===) /{skip=0} /^=== .*\/CN=(AAA Certificate Services|emSign ECC Root CA - G3)$/{skip=1} !skip' "$backup" \
          | "$grep" -vE '^(###|===) .*/CN=(AAA Certificate Services|emSign ECC Root CA - G3)$' >"$tmp"
        chmod 644 "$tmp"
        chown root:wheel "$tmp"
        mv "$tmp" "$file"

        # Offline proof. A broken filter must not pass as a fix.
        if "$grep" -qF "$aaa" "$file" || "$grep" -qF "$emsign" "$file"; then
          cp -p "$backup" "$file"
          echo "patch failed, rolled back"
          exit 1
        fi

        # curl exit 60 means the peer refuses the chain. That is the wanted state.
        # Exit 0 means the chain still validates. Any other exit gives no verdict,
        # so a boot without network must not count as success.
        # The probe reads $file, not the environment. caEnv points curl at the
        # filtered bundle, so an ambient run would hide a bad patch.
        probe() {
          rc=0
          ${pkgs.coreutils}/bin/env -u SSL_CERT_FILE -u CURL_CA_BUNDLE -u NIX_SSL_CERT_FILE \
            /usr/bin/curl -s -o /dev/null --max-time 10 --cacert "$file" "https://$1/" || rc=$?
          echo "$rc"
        }

        aaa_state=0
        emudhra_state=0
        attempt=1
        while [ "$attempt" -le 12 ]; do
          aaa_code=$(probe dv-g3b-aaa-emudhra.we-have-a-problem.com)
          emudhra_code=$(probe dv-g3b-emudhra.we-have-a-problem.com)
          echo "probe $attempt: aaa exit $aaa_code, emudhra exit $emudhra_code"
          if [ "$aaa_code" -eq 0 ] || [ "$emudhra_code" -eq 0 ]; then
            cp -p "$backup" "$file"
            echo "EXPOSED, rolled back"
            exit 1
          fi
          if [ "$aaa_code" -eq 60 ]; then aaa_state=1; fi
          if [ "$emudhra_code" -eq 60 ]; then emudhra_state=1; fi
          if [ "$aaa_state" -eq 1 ] && [ "$emudhra_state" -eq 1 ]; then
            echo "fixed: stripped revoked roots from $file"
            exit 0
          fi
          attempt=$((attempt + 1))
          if [ "$attempt" -le 12 ]; then sleep 10; fi
        done

        echo "unverified: probes got no verdict, patch kept"
        exit 2
      '';
      crawl4aiPort = 11235;
      # Pin the arm64 sub-manifest, so the LaunchAgent cannot follow a moved tag.
      crawl4aiImage = "docker.io/unclecode/crawl4ai:latest@sha256:7e90847dfd89239fee39e1fb5b9d0bd47b2d77842a9f5d794c5fee589bb86850";
      crawl4aiApiToken = builtins.substring 0 64 (
        builtins.hashString "sha256" "pi-crawl4ai-/Users/${username}"
      );
      searxngPort = 8888;
      manzanasPort = 7433;
      argentPort = 4000;
      tailscalePackage = config.services.tailscale.package;
      # Pin the multi-arch OCI *index* digest, not a platform sub-manifest: podman
      # then selects the native image. Pinning the amd64 sub-manifest digest made
      # arm64 hosts run the image under qemu, which segfaults.
      searxngImage = "docker.io/searxng/searxng:2026.9.22-2ed96e6fc@sha256:f6f67c89efdac7b1bd4805703764ecaa9d0777b86a101b86cae4f1563de4d627";
      podmanBootstrap = ''
        configure_podman_socket() {
          socket=$(
            podman machine inspect podman-machine-default \
              --format '{{.ConnectionInfo.PodmanSocket.Path}}' 2>/dev/null || true
          )
          if [ -n "$socket" ] && [ -S "$socket" ]; then
            export CONTAINER_HOST="unix://$socket"
          fi
        }

        wait_for_podman() {
          for _ in $(seq 1 120); do
            podman info >/dev/null 2>&1 && return 0
            sleep 2
          done
          echo "podman API not ready after 240s" >&2
          return 1
        }

        reset_podman_machine() {
          echo "resetting podman machine after storage failure" >&2
          podman machine stop 2>/dev/null || true
          podman machine rm -f podman-machine-default 2>/dev/null || true
          podman machine init --cpus 2 --memory 4096 --disk-size 30
          podman machine start
          configure_podman_socket
          wait_for_podman
        }

        ensure_podman() {
          if [ -z "$(podman machine list -q 2>/dev/null | head -n1)" ]; then
            podman machine init --cpus 2 --memory 4096 --disk-size 30
          fi
          if ! podman info >/dev/null 2>&1; then
            if ! podman machine start; then
              reset_podman_machine
              return 0
            fi
          fi
          configure_podman_socket
          wait_for_podman
        }

        storage_error() {
          grep -qE 'lower layer|overlay/diff' "$1" 2>/dev/null
        }

        ensure_podman_storage() {
          local errfile="$storageCheckErrfile"
          podman pull "$image" || true
          if podman run --rm --entrypoint "" "$image" /bin/sh -c "exit 0" 2>"$errfile"; then
            return 0
          fi
          if storage_error "$errfile"; then
            reset_podman_machine
            podman pull "$image" || true
            podman run --rm --entrypoint "" "$image" /bin/sh -c "exit 0" 2>"$errfile" || {
              cat "$errfile" >&2
              return 1
            }
            return 0
          fi
          cat "$errfile" >&2
          return 1
        }
      '';
      piCrawl4aiServe = pkgs.writeShellApplication {
        name = "pi-crawl4ai-serve";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.podman
        ];
        text = ''
          set -euo pipefail
          port=${toString crawl4aiPort}
          image=${crawl4aiImage}
          token=${crawl4aiApiToken}
          stateDir="$HOME/.local/state"
          lockDir="$stateDir/crawl4ai-serve.lock"
          mkdir -p "$stateDir"

          # Homebrew podman owns the macOS VM; prepend without clobbering runtimeInputs PATH.
          export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

          service_healthy() {
            curl -sf -o /dev/null "http://127.0.0.1:$port/health" 2>/dev/null
          }

          clear_stale_lock() {
            if [ ! -d "$lockDir" ]; then
              return 0
            fi
            if service_healthy; then
              return 0
            fi
            if pgrep -f 'pi-crawl4ai-serve' >/dev/null 2>&1; then
              return 0
            fi
            echo "clearing stale crawl4ai lock" >&2
            rmdir "$lockDir" 2>/dev/null || true
          }

          clear_stale_lock
          if ! mkdir "$lockDir" 2>/dev/null; then
            echo "crawl4ai serve already starting; deferring to launchd retry" >&2
            exit 1
          fi
          trap 'rmdir "$lockDir" 2>/dev/null || true' EXIT

          storageCheckErrfile="$stateDir/crawl4ai.storage-check.stderr"
          ${podmanBootstrap}
          ensure_podman
          ensure_podman_storage

          podman rm -f pi-crawl4ai 2>/dev/null || true
          exec podman run --rm --name pi-crawl4ai --shm-size=1g \
            -p "127.0.0.1:$port:11235" \
            -e "CRAWL4AI_API_TOKEN=$token" \
            "$image"
        '';
      };
      piSearxngServe = pkgs.writeShellApplication {
        name = "pi-searxng-serve";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.podman
        ];
        text = ''
          set -euo pipefail
          port=${toString searxngPort}
          image=${searxngImage}
          stateDir="$HOME/.local/state"
          lockDir="$stateDir/searxng-serve.lock"
          settingsFile="$HOME/.local/share/pi-searxng/settings.yml"
          mkdir -p "$stateDir"

          # Homebrew podman owns the macOS VM; prepend without clobbering runtimeInputs PATH.
          export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

          if [ -L "$settingsFile" ]; then
            echo "$settingsFile must be a regular file, not a symlink: podman-machine VM cannot resolve /nix/store symlinks" >&2
            exit 1
          fi

          if [ ! -f "$settingsFile" ]; then
            echo "missing $settingsFile; must be written by the home-manager pi-coding-agent activation" >&2
            exit 1
          fi

          service_healthy() {
            curl -sf -o /dev/null "http://127.0.0.1:$port/healthz"
          }

          clear_stale_lock() {
            if [ ! -d "$lockDir" ]; then
              return 0
            fi
            if service_healthy; then
              return 0
            fi
            if pgrep -f 'pi-searxng-serve' >/dev/null 2>&1; then
              return 0
            fi
            echo "clearing stale searxng lock" >&2
            rmdir "$lockDir" 2>/dev/null || true
          }

          clear_stale_lock
          if ! mkdir "$lockDir" 2>/dev/null; then
            echo "searxng serve already starting; deferring to launchd retry" >&2
            exit 1
          fi
          trap 'rmdir "$lockDir" 2>/dev/null || true' EXIT

          storageCheckErrfile="$stateDir/searxng.storage-check.stderr"
          ${podmanBootstrap}
          ensure_podman
          ensure_podman_storage

          podman rm -f pi-searxng 2>/dev/null || true
          exec podman run --rm --name pi-searxng \
            -p "127.0.0.1:$port:8080" \
            -v "$HOME/.local/share/pi-searxng/settings.yml:/etc/searxng/settings.yml:ro" \
            "$image"
        '';
      };
      # A flake input source tree is neither a derivation nor an output, so no
      # keep-* setting roots it. This roots the trees of the current lock.
      rootFlakeSources = pkgs.writeShellApplication {
        name = "root-flake-sources";
        runtimeInputs = with pkgs; [
          nix
          python3
          coreutils
        ];
        text = builtins.readFile ../../scripts/root-flake-sources.sh;
      };
      # Simulators exhaust kern.maxproc before RAM. nix-darwin has no option for
      # a kernel tunable, so a root job sets it. /etc/sysctl.conf carries the
      # value across a reboot, because the runtime write can be refused.
      raiseProcessLimit = pkgs.writeShellApplication {
        name = "raise-process-limit";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          maxproc=8192
          maxprocperuid=4096
          /usr/sbin/sysctl -w kern.maxproc="$maxproc" || true
          /usr/sbin/sysctl -w kern.maxprocperuid="$maxprocperuid" || true
          printf 'kern.maxproc=%s\nkern.maxprocperuid=%s\n' "$maxproc" "$maxprocperuid" >/etc/sysctl.conf
          /usr/sbin/sysctl kern.maxproc kern.maxprocperuid
          # The login session keeps a soft limit of 2666. A user process cannot
          # raise it, so a root job enters the user bootstrap and sets it there.
          uid=$(/usr/bin/id -u ${username})
          /bin/launchctl asuser "$uid" /bin/launchctl limit maxproc "$maxprocperuid" "$maxprocperuid" || true
          /bin/launchctl asuser "$uid" /bin/launchctl limit maxproc || true
        '';
      };
    in
    {
      nixpkgs.overlays = common-overlays;
      nixpkgs.config = common-nixpkgs-config;
      nixpkgs.hostPlatform = "aarch64-darwin";
      system.stateVersion = 6;
      # The "options.json ... without a proper context" eval warning actually
      # came from home-manager's reference manpage (manual.manpages.enable,
      # disabled in home-modules/home.nix), not from nix-darwin. Keep the
      # nix-darwin manual disabled anyway — it is unnecessary on macOS.
      documentation.enable = false;

      # A blocklist re-derives pkgs.cacert and loses its substitute, and the
      # builder fails on a name that nss 3.131.1 no longer ships. That certdata
      # already drops both revoked roots, so cacertFiltered below is the guard.
      security.pki.installCACerts = true;

      nix = {
        enable = false;
      };

      # Open-source tailscaled, not the GUI app: no login item, no manual click.
      # Join once with `sudo tailscale up --hostname=macmini`.
      services.tailscale.enable = true;

      # The module sets RunAtLoad only and keeps the node key in the login
      # keychain, so a boot with no GUI login yields a daemon that cannot sign
      # and a peer that shows offline until someone signs in. The override puts
      # the state on disk and adds the restart the module leaves out.
      # --state takes a plain path. A "file:" prefix leaves tailscaled to create
      # a relative "file:" directory, which fails on the read-only root.
      launchd.daemons.tailscaled.command = lib.mkForce (
        pkgs.writeShellScript "tailscaled-headless" ''
          set -u
          mkdir -p /var/lib/tailscale
          ${tailscalePackage}/bin/tailscaled --state=/var/lib/tailscale/tailscaled.state &
          pid=$!
          trap 'kill $pid' TERM INT
          for _ in $(seq 1 30); do
            ${tailscalePackage}/bin/tailscale status >/dev/null 2>&1 && break
            sleep 2
          done
          # A reusable auth key in this root-only file finishes a headless login.
          if [ -r /var/db/tailscale-authkey ]; then
            ${tailscalePackage}/bin/tailscale up \
              --authkey=file:/var/db/tailscale-authkey \
              --hostname=${lib.toLower hostname} || true
          fi
          wait $pid
        ''
      );

      launchd.daemons.tailscaled.serviceConfig = {
        KeepAlive = {
          SuccessfulExit = false;
        };
        ThrottleInterval = 60;
        StandardOutPath = "/var/log/tailscaled.log";
        StandardErrorPath = "/var/log/tailscaled.log";
      };

      # A sleeping console stalls the simulators that agents drive.
      power.sleep = {
        computer = "never";
        display = "never";
      };

      # Apple sshd. Activation turns Remote Login on, and sshd reads keys from
      # /etc/ssh/nix_authorized_keys.d, so System Settings needs no change.
      services.openssh = {
        enable = true;
        # sshd forwards no variables by default. COLORTERM gates truecolor in nvim.
        extraConfig = ''
          AcceptEnv COLORTERM TERM_PROGRAM
        '';
      };

      # sshd reads the login shell from the passwd record. nix-darwin touches
      # only the accounts in users.knownUsers, so the shell above never lands
      # for the admin account. nix-darwin runs only the named activation
      # scripts, so this hook goes into extraActivation.

      # manzanasd reads a named profile from ~/qa. simslim's default profile
      # disables the speech daemons that the iOS 26.5 hardware-keyboard typing
      # path needs, so keep that category on.
      system.activationScripts.extraActivation.text = ''
        echo "setting login shell to zsh..." >&2
        dscl . -create /Users/${username} UserShell /run/current-system/sw/bin/zsh
        install -d -o ${username} -g staff /Users/${username}/qa
        printf '%s\n' '{"name":"qasafe","description":"default minus speech daemons","except":["siri"]}' \
          > /Users/${username}/qa/qasafe.json
        chown ${username}:staff /Users/${username}/qa/qasafe.json
      '';

      # Determinate Nix manages daemon itself; nix-darwin's nix.gc options
      # are inert.  Ditch old profile generations daily with nh instead.
      # Two earlier faults: nothing ran at boot, so the job never left
      # "never exited"; and launchd hands out a bare PATH, so nh missed nix.
      # A calendar time survives the daemon re-bootstrap every switch does.
      # /nix is a noauto volume that mounts late at boot, so a raw /nix/store
      # program fails to spawn. Wait for the mount before exec.
      launchd.daemons.nix-gc = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            "/bin/wait4path /nix/store && exec ${pkgs.nh}/bin/nh clean all --keep 3 --optimise --no-direnv"
          ];
          StartCalendarInterval = [
            {
              Hour = 4;
              Minute = 0;
            }
          ];
          RunAtLoad = true;
          EnvironmentVariables = caEnv // {
            PATH = "/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          StandardOutPath = "/var/log/nix-gc.stdout";
          StandardErrorPath = "/var/log/nix-gc.stderr";
        };
      };

      # The root job above sees system and root profiles only. Home-manager
      # generations sit in the user profile, so a user agent prunes those.
      # pi-ssh-image-clipboard server: launchd itself binds 127.0.0.1:7779 and
      # runs pngpaste once per connection, so no daemon sits idle. The ssh
      # RemoteForward above reaches this port from Ramsay; the extension there
      # writes the bytes to /tmp/pi-clipboard-<uuid>.png and inserts the path.
      # StandardErrorPath keeps pngpaste's "no image" text off the socket.
      launchd.user.agents.pi-clip-serve = {
        command = "${pkgs.pngpaste}/bin/pngpaste -";
        serviceConfig = {
          inetdCompatibility.Wait = false;
          Sockets.ListenerTCP = {
            SockFamily = "IPv4";
            SockNodeName = "127.0.0.1";
            SockServiceName = "7779";
            SockType = "stream";
          };
          StandardErrorPath = "/Users/${username}/Library/Logs/pi-clip-serve.stderr.log";
        };
      };

      launchd.user.agents.nix-gc = {
        serviceConfig = {
          ProgramArguments = [
            "${pkgs.nh}/bin/nh"
            "clean"
            "user"
            "--keep"
            "3"
            "--no-direnv"
          ];
          StartCalendarInterval = [
            {
              Hour = 4;
              Minute = 0;
            }
          ];
          RunAtLoad = true;
          EnvironmentVariables.PATH = "/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          StandardOutPath = "/Users/${username}/Library/Logs/nix-gc.stdout.log";
          StandardErrorPath = "/Users/${username}/Library/Logs/nix-gc.stderr.log";
        };
      };

      # /etc/ssl/cert.pem is root-owned, so this needs a daemon, not an agent.
      launchd.daemons.fix-ssl-cert-pem = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            "/bin/wait4path /nix/store && exec ${fixSslCertPem}"
          ];
          RunAtLoad = true;
          # A macOS update can restore the file between reboots. A clean run exits
          # before any network probe, so the interval costs nothing.
          StartInterval = 86400;
          EnvironmentVariables = caEnv;
          StandardOutPath = "/var/log/fix-ssl-cert-pem.log";
          StandardErrorPath = "/var/log/fix-ssl-cert-pem.log";
        };
      };

      # Simulators run out of processes before they run out of RAM.
      launchd.daemons.process-limit = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            "/bin/wait4path /nix/store && exec ${lib.getExe raiseProcessLimit}"
          ];
          RunAtLoad = true;
          StandardOutPath = "/var/log/process-limit.log";
          StandardErrorPath = "/var/log/process-limit.log";
        };
      };

      # Tailnet HTTPS for the simulator endpoint. This mirrors the NixOS
      # tailscale-serve jobs; each svc: name must exist in the tailnet admin.
      # The argent tool-server refuses non-loopback Host headers, so it gets
      # no entry here.
      launchd.daemons.tailscale-serve-sim = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            ''
              /bin/wait4path /nix/store
              for _ in $(seq 1 30); do
                ${tailscalePackage}/bin/tailscale status >/dev/null 2>&1 && break
                sleep 2
              done
              ${tailscalePackage}/bin/tailscale serve --yes --service=svc:manzanas --https=443 127.0.0.1:${toString manzanasPort}
            ''
          ];
          RunAtLoad = true;
          # A tag or ACL change arrives after boot, so retry a failed run.
          KeepAlive = {
            SuccessfulExit = false;
          };
          ThrottleInterval = 60;
          StandardOutPath = "/var/log/tailscale-serve-sim.log";
          StandardErrorPath = "/var/log/tailscale-serve-sim.log";
        };
      };

      # Engram persistent-memory HTTP server (default port 7437). The
      # gentle-engram Pi extension talks to this over localhost; without it
      # mem_* tools fail with "Engram server not running". RunAtLoad starts it
      # at boot, KeepAlive restarts it on crash/exit. DB + logs live in
      # ~/.engram (created on first serve).
      launchd.daemons.engram = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            "/bin/wait4path /nix/store && exec ${self.packages.${system}.engram}/bin/engram serve"
          ];
          # Daemons run as root unless UserName is set. Pin the user so the
          # DB and file ownership stay with the account.
          UserName = username;
          # launchd daemon/agent context does not set $HOME; engram refuses
          # to start without it ("determine home directory: $HOME is not
          # defined"). Pin it so the DB stays at ~/.engram.
          EnvironmentVariables = {
            HOME = "/Users/${username}";
            USER = username;
            PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${pkgs.podman}/bin:${pkgs.coreutils}/bin";
          };
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 30;
          WorkingDirectory = "/Users/${username}";
          StandardOutPath = "/Users/${username}/.engram/serve.stdout.log";
          StandardErrorPath = "/Users/${username}/.engram/serve.stderr.log";
        };
      };

      # Crawl4AI fetch server for pi-web-access (fetch_content fallback).
      # Linux pi hosts use systemd.user.services.crawl4ai in pi-coding-agent.nix;
      # darwin has no user systemd, so mirror engram as a launchd daemon.
      launchd.daemons.crawl4ai = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            "/bin/wait4path /nix/store && exec ${piCrawl4aiServe}/bin/pi-crawl4ai-serve"
          ];
          UserName = username;
          EnvironmentVariables = {
            HOME = "/Users/${username}";
            USER = username;
            PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${pkgs.podman}/bin:${pkgs.coreutils}/bin";
          };
          RunAtLoad = true;
          KeepAlive = true;
          # Avoid overlapping podman machine boots when the agent restarts quickly.
          ThrottleInterval = 30;
          WorkingDirectory = "/Users/${username}";
          StandardOutPath = "/Users/${username}/.local/state/crawl4ai.stdout.log";
          StandardErrorPath = "/Users/${username}/.local/state/crawl4ai.stderr.log";
        };
      };

      # SearXNG meta-search for pi web-search (http://127.0.0.1:8888).
      # Linux pi hosts use systemd.user.services.searxng in pi-coding-agent.nix;
      # darwin has no user systemd, so mirror engram as a launchd daemon.
      launchd.daemons.searxng = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            "/bin/wait4path /nix/store && exec ${piSearxngServe}/bin/pi-searxng-serve"
          ];
          UserName = username;
          EnvironmentVariables = {
            HOME = "/Users/${username}";
            USER = username;
            PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${pkgs.podman}/bin:${pkgs.coreutils}/bin";
          };
          RunAtLoad = true;
          KeepAlive = true;
          # Avoid overlapping podman machine boots when the agent restarts quickly.
          ThrottleInterval = 30;
          WorkingDirectory = "/Users/${username}";
          StandardOutPath = "/Users/${username}/.local/state/searxng.stdout.log";
          StandardErrorPath = "/Users/${username}/.local/state/searxng.stderr.log";
        };
      };

      # manzanasd hands out simulator leases to tailnet agents on port 7433.
      # It binds loopback and tailscale serve publishes it. Logs go to
      # ~/Library/Logs because launchd cannot create a missing parent dir.
      # No bearer token: the Tailscale ACL on svc:manzanas is the only gate.
      # A token-free daemon also closes POST /v0/devices, which spawns host processes.
      launchd.daemons.manzanasd = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            ''
              /bin/wait4path /nix/store
              # The pool takes UDIDs. Resolve the four names at launch, so a
              # recreated sim rejoins. CoreSimulatorService can lag at login.
              pool_sims=
              for _ in $(seq 1 15); do
                pool_sims=$(/usr/bin/xcrun simctl list devices -j \
                  | ${pkgs.jq}/bin/jq -r '[.devices[][] | select(.name | test("^slim-[1-4]$"))] | sort_by(.name) | map(.udid) | join(",")')
                [ -n "$pool_sims" ] && break
                sleep 2
              done
              [ -n "$pool_sims" ] || echo "warn: no pool sims resolved" >&2
              exec env MANZANASD_POOL_SIMS="$pool_sims" ${self.packages.${system}.manzanas}/bin/manzanasd \
                -addr 127.0.0.1:${toString manzanasPort} \
                -axe ${self.packages.${system}.axe}/bin/axe \
                -simbridge ${self.packages.${system}.manzanas}/bin/simbridge \
                -pool-slim-profile qasafe \
                -pool-max-running 4 \
                -warm-max-targets 4 \
                -pool-footprint-cap-mb 12288 \
                -pool-watchdog-interval 5m
            ''
          ];
          UserName = username;
          EnvironmentVariables = {
            HOME = "/Users/${username}";
            USER = username;
            # The daemon has no flag for the simslim path, only this variable.
            MANZANASD_SIMSLIM = "${self.packages.${system}.simslim}/bin/simslim";
            PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 30;
          WorkingDirectory = "/Users/${username}";
          StandardOutPath = "/Users/${username}/Library/Logs/manzanasd.stdout.log";
          StandardErrorPath = "/Users/${username}/Library/Logs/manzanasd.stderr.log";
        };
      };

      # AXe reads the accessibility tree of the Aqua session. sshd gives a
      # background session, and `open` there fails with -10810, so the window
      # opens at login from this Aqua job instead.
      launchd.user.agents.simulator = {
        serviceConfig = {
          ProgramArguments = [
            "/usr/bin/open"
            "-a"
            "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app"
          ];
          LimitLoadToSessionType = "Aqua";
          RunAtLoad = true;
          StandardOutPath = "/Users/${username}/Library/Logs/simulator.log";
          StandardErrorPath = "/Users/${username}/Library/Logs/simulator.log";
        };
      };

      # Every key the mini reads, mounted at /run/agenix by the darwin agenix
      # daemon. The home-manager agenix agent needs a GUI session, so the headless
      # mini gets nothing from it. The owner is the login user, so the agent
      # daemons and every shell can read the files. argent-server-token is the
      # bearer token for the shared argent tool-server below.
      age.secrets =
        lib.genAttrs
          [
            "argent-server-token"
            "cline-api-key"
            "commandcode-api-key"
            "context7-api-key"
            "deepseek-api-key"
            "github-mcp-token"
            "immich-mcp-api-key"
            "mercury-ai-token"
            "opencode-api-key"
            "openrouter-api-key"
            "pi-mcp-adapter-oauth-file-key"
          ]
          (name: {
            file = ../../secrets/${name}.age;
            owner = username;
          });

      # Shared argent tool-server. Run the bundled entry directly: the
      # `argent server start` CLI mints its own token and prints it to stdout,
      # which defeats a fixed token from the secret store. The entry reads
      # ARGENT_AUTH_TOKEN, so our token reaches the server unchanged.
      launchd.daemons.argent = {
        serviceConfig = {
          ProgramArguments = [
            "/bin/sh"
            "-c"
            ''
              /bin/wait4path /nix/store
              token=$(cat ${config.age.secrets.argent-server-token.path}) || exit 1
              [ -n "$token" ] || exit 1
              exec env ARGENT_AUTH_TOKEN="$token" ARGENT_HOST=127.0.0.1 ARGENT_PORT=${toString argentPort} \
                ${pkgs.nodejs_22}/bin/node ${self.packages.${system}.argent}/libexec/argent/dist/tool-server.cjs start
            ''
          ];
          UserName = username;
          EnvironmentVariables = {
            HOME = "/Users/${username}";
            USER = username;
            # The server spawns helper binaries beside the package.
            PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${pkgs.nodejs_22}/bin";
          };
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 30;
          WorkingDirectory = "/Users/${username}";
          StandardOutPath = "/Users/${username}/Library/Logs/argent.stdout.log";
          StandardErrorPath = "/Users/${username}/Library/Logs/argent.stderr.log";
        };
      };

      imports = [
        inputs.home-manager.darwinModules.home-manager
        inputs.nix-homebrew.darwinModules.nix-homebrew
        inputs.stylix.darwinModules.stylix
        self.fonts
        self.stylixCommon
      ];

      users.users.${username} = {
        home = "/Users/${username}";
        shell = pkgs.zsh;
        openssh.authorizedKeys.keys = with self.sshKeys; [
          Goofeus
          GoofyDesky
          GoofyEnvy
          Droid
          Ramsay
          RamsayAgentSsh
        ];
      };

      environment.shells = with pkgs; [
        bashInteractive
        zsh
      ];

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = {
          inherit
            inputs
            hostname
            username
            ;
        };
        backupFileExtension = "hm-backup";
        users.${username} = lib.mkMerge [
          self.homeConfigurations.MacMini
          {
            home.activation.rootFlakeSources = inputs.home-manager.lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              log="$HOME/Library/Logs/root-flake-sources.log"
              mkdir -p "$HOME/Library/Logs"
              ${lib.getExe rootFlakeSources} ${lib.escapeShellArg self.outPath} >>"$log" 2>&1 || true
              tail -n 200 "$log" >"$log.trimmed" && mv "$log.trimmed" "$log"
            '';
          }
        ];
      };

      environment.variables = {
        EDITOR = "nvim";
        VISUAL = "nvim";
        DEVELOPER_DIR = "/Applications/Xcode.app/Contents/Developer";
        SHELL = "${pkgs.zsh}/bin/zsh";
      }
      // caEnv;

      launchd.user.agents.ca-env-setenv = {
        serviceConfig = {
          ProgramArguments = [ "${caEnvSetenv}" ];
          RunAtLoad = true;
          StartInterval = 300;
          StandardOutPath = "/Users/${username}/Library/Logs/ca-env-setenv.stdout.log";
          StandardErrorPath = "/Users/${username}/Library/Logs/ca-env-setenv.stderr.log";
        };
      };

      # ssh to Ramsay, Mac side of pi-ssh-image-clipboard. The RemoteForward
      # tunnels the launchd clipboard server on 127.0.0.1:7779 into
      # /home/agent/.pi-clip/macmini.sock on Ramsay. SetEnv names the box for
      # the login hook there; stock sshd takes LC_* variables without AcceptEnv.
      # nix-darwin has no programs.ssh.enable or matchBlocks, so use extraConfig.
      # ForwardX11 is gone on purpose: the extension registers only when the
      # pi process has no DISPLAY, and X11 forwarding sets it. The FQDN joins the
      # pattern so a connection by Tailscale name gets the same forward.
      programs.ssh.extraConfig = ''
        Host ramsay ramsay.dab-octatonic.ts.net
          User agent
          ControlMaster auto
          ControlPath ~/.ssh/cm-%r@%h:%p
          ControlPersist yes
          ServerAliveInterval 30
          RemoteForward /home/agent/.pi-clip/macmini.sock localhost:7779
          SetEnv LC_PI_CLIP=macmini
      '';

      environment.systemPackages =
        with pkgs;
        [
          fzf
          ripgrep
          nixfmt
          nixd
          nh
          nvd
          nix-output-monitor
          # Dump the macOS clipboard image to stdout for pi on a remote host.
          pngpaste
          fastfetch
          stats
          base16-shell-preview
          jq
          mas
          git-credential-manager
          cocoapods
          ruby_3_4
          nix-search-cli
          swift-format
          swiftlint
          xcbeautify
          sourcekit-lsp
          dua
          eza
          ollama
          stylua
          podman-tui
          go_1_27
          bat
          llama-cpp
          self.packages.${pkgs.stdenv.hostPlatform.system}.simslim
          inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.agenix
          inputs.codegraph.packages.${pkgs.stdenv.hostPlatform.system}.default
          nightlight
          bash-language-server
          shfmt
          shellcheck
          uv
          # Argent MCP server: pi's mcp.json spawns bare "argent", so it must be on the
          # global PATH, not just a devshell. Deduplicated from dev-shells/drpom.
          self.packages.${pkgs.stdenv.hostPlatform.system}.argent
          self.packages.${pkgs.stdenv.hostPlatform.system}.manzanas
          self.packages.${pkgs.stdenv.hostPlatform.system}.launchk
        ]
        ++ (with pkgs.darwin; [
          file_cmds
          text_cmds
          developer_cmds
        ]);

      nix-homebrew = {
        enable = true;
        enableRosetta = true;
        user = username;
        autoMigrate = true;
      };

      homebrew = {
        enable = true;
        casks = [
          "google-chrome"
          "github-copilot-for-xcode"
          "vial"
          "android-studio"
          "android-platform-tools"
          "locationsimulator"
          "zulu@17"
          # "chromium"
          "ghostty"
          "figma"
          "vorssaint"
          # X11 for ssh -X: gives the Mac an X server plus /opt/X11/bin/xauth,
          # which ssh needs for ForwardX11.
          "xquartz"
        ];
        brews = [
          "xcode-build-server"
          "podman"
          "podman-compose"
          "fastlane"
          "blueutil"
        ];
        onActivation.cleanup = "zap";
        # masApps = { "Yoink" = 457622435; };
      };

      fonts.packages = with pkgs; [
        nerd-fonts.iosevka-term
        inter
        noto-fonts-cjk-serif
        noto-fonts-color-emoji
      ];

      services.aerospace = {
        enable = true;
        settings = {
          "config-version" = 2;
          "default-root-container-layout" = "tiles";
          "default-root-container-orientation" = "auto";
          "enable-normalization-flatten-containers" = true;
          "enable-normalization-opposite-orientation-for-nested-containers" = true;
          "accordion-padding" = 30;

          "key-mapping"."preset" = "qwerty";

          # Match prior yabai gap behavior as closely as possible.
          gaps = {
            inner = {
              horizontal = 5;
              vertical = 5;
            };
            outer = {
              left = 0;
              bottom = 0;
              top = 0;
              right = 0;
            };
          };

          mode.main.binding = {
            # Focus navigation (Vim-style hjkl directional mapping)
            "alt-h" = "focus left";
            "alt-j" = "focus down";
            "alt-k" = "focus up";
            "alt-l" = "focus right";

            # Swap windows
            "alt-shift-h" = "swap left";
            "alt-shift-j" = "swap down";
            "alt-shift-k" = "swap up";
            "alt-shift-l" = "swap right";

            # Window management
            "alt-f" = "fullscreen";
            "alt-t" = "layout floating tiling";
            "alt-d" = "close";

            # Workspace switching
            "alt-0" = "workspace 0";

            # Workspace 1 for ghostty
            "alt-1" = "workspace 1";
            "alt-w" = "workspace 1";

            # Workspace 2
            "alt-2" = "workspace 2";
            "alt-e" = "workspace 2";

            # Workspace 3 for zen
            "alt-3" = "workspace 3";
            "alt-r" = "workspace 3";

            "alt-4" = "workspace 4";
            "alt-5" = "workspace 5";
            "alt-6" = "workspace 6";
            "alt-7" = "workspace 7";
            "alt-8" = "workspace 8";
            "alt-9" = "workspace 9";

            # Move windows to workspaces
            "alt-shift-0" = "move-node-to-workspace --focus-follows-window 0";
            "alt-shift-1" = "move-node-to-workspace --focus-follows-window 1";
            "alt-shift-2" = "move-node-to-workspace --focus-follows-window 2";
            "alt-shift-3" = "move-node-to-workspace --focus-follows-window 3";
            "alt-shift-4" = "move-node-to-workspace --focus-follows-window 4";
            "alt-shift-5" = "move-node-to-workspace --focus-follows-window 5";
            "alt-shift-6" = "move-node-to-workspace --focus-follows-window 6";
            "alt-shift-7" = "move-node-to-workspace --focus-follows-window 7";
            "alt-shift-8" = "move-node-to-workspace --focus-follows-window 8";
            "alt-shift-9" = "move-node-to-workspace --focus-follows-window 9";

            # Resize windows (closest AeroSpace equivalents)
            "alt-u" = "resize height -50";
            "alt-i" = "resize height +50";
            "alt-o" = "resize width -50";
            "alt-p" = "resize width +50";
            "alt-shift-u" = "resize height +50";
            "alt-shift-i" = "resize height -50";
            "alt-shift-o" = "resize width +50";
            "alt-shift-p" = "resize width -50";

            # Focus key apps
            # "alt-w" = "exec-and-forget osascript -e 'tell application \"Ghostty\" to activate'";
            # "alt-r" = "exec-and-forget osascript -e 'tell application \"Zen\" to activate'";
            "alt-x" = "exec-and-forget osascript -e 'tell application \"Xcode\" to activate'";
            "alt-a" = "exec-and-forget osascript -e 'tell application \"Android Studio\" to activate'";
            "alt-s" = "exec-and-forget osascript -e 'tell application \"Simulator\" to activate'";
            "alt-c" = "exec-and-forget osascript -e 'tell application \"Google Chrome\" to activate'";

          };

          on-window-detected = [
            {
              "if".app-id = "com.mitchellh.ghostty";
              run = "layout floating";
            }
          ];
        };
      };

      system = {
        defaults = {
          finder = {
            AppleShowAllFiles = true;
            AppleShowAllExtensions = true;
          };
          dock = {
            autohide = true;
            autohide-delay = 0.0;
            autohide-time-modifier = 0.2;
            expose-animation-duration = 0.2;
            persistent-apps = [ ];
          };
          NSGlobalDomain = {
            ApplePressAndHoldEnabled = false;
            _HIHideMenuBar = true;
          };
          CustomUserPreferences = {
            "com.apple.loginwindow" = {
              LoginwindowLaunchesRelaunchApps = false;
            };
          };
          # No auto-login. A boot parks at the login window, and an operator
          # logs in. AXe needs that Aqua session, and a lock keeps it: measured
          # 19 Nov 2026, the simulator answered with the screen locked.
          screensaver = {
            askForPassword = true;
            askForPasswordDelay = 0;
          };
        };
        primaryUser = username;
      };
    };

}
