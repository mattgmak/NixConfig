_:
{
  perSystem =
    { pkgs, ... }:
    let
      vesktop = pkgs.callPackage (
        {
          lib,
          stdenv,
          fetchurl,
          autoPatchelfHook,
          copyDesktopItems,
          alsa-lib,
          at-spi2-core,
          cups,
          dbus,
          expat,
          fontconfig,
          glib,
          gsettings-desktop-schemas,
          gtk3,
          libdrm,
          libGL,
          libgbm,
          libx11,
          libxcomposite,
          libxdamage,
          libxext,
          libxfixes,
          libxkbcommon,
          libxrandr,
          libxshmfence,
          nspr,
          nss,
          pango,
          pipewire,
          libpulseaudio,
          libxt,
          libxtst,
        }:
        stdenv.mkDerivation (finalAttrs: {
          pname = "vesktop";
          version = "1.7.2";

          # TODO: drop once nixpkgs ships vesktop 1.7.x (pin 3ed67ec has 1.6.7
          # with electron_43; upstream 1.7.x pins electron 45.x).
          # Upstream electron-builder output: electron binary plus resources/app.asar.
          src = fetchurl {
            url =
              let
                suffix = lib.optionalString stdenv.hostPlatform.isAarch64 "-arm64";
              in
              "https://github.com/Vencord/Vesktop/releases/download/v${finalAttrs.version}/vesktop-${finalAttrs.version}${suffix}.tar.gz";
            hash =
              if stdenv.hostPlatform.isAarch64 then
                "sha256-ppJ5lYQDae25QLMaCh7BxeP/+GKGkmJ1R6m2vwEiuOs="
              else
                "sha256-SINz2Vk2AtmRImt1HHA3lnL0QRrgFCx+BLutO9mn1Q4=";
          };

          sourceRoot = "vesktop-${finalAttrs.version}";

          # Upstream tarball ships no icon; fetch the app icon from the repo.
          icon = fetchurl {
            url = "https://raw.githubusercontent.com/Vencord/Vesktop/v${finalAttrs.version}/build/icon.svg";
            hash = "sha256-fQ+dvbPIb4AFd9f7JqIt7+twJdEMQF9jTTwrk5p1vn8=";
          };

          nativeBuildInputs = [
            autoPatchelfHook
            copyDesktopItems
            pkgs.nodejs
          ];

          buildInputs = [
            alsa-lib
            at-spi2-core
            cups
            dbus
            expat
            fontconfig
            glib
            gsettings-desktop-schemas
            gtk3
            libdrm
            libGL
            libgbm
            libxkbcommon
            nspr
            nss
            pango
            libx11
            libxcomposite
            libxdamage
            libxext
            libxfixes
            libxrandr
            libxshmfence
            pipewire
            libpulseaudio
            libxt
            libxtst
          ];

          # Prebuilt binary: keep its symbols and bundled libraries.
          dontStrip = true;

          # The release tarball ships every app file inside app.asar and no
          # app.asar.unpacked dir. A native module inside an archive cannot
          # load, so venmic (screen-share audio) and the input hook fail. Move
          # the native modules out and flag them unpacked in the header.
          buildPhase = ''
            runHook preBuild
            pushd resources
            cat > unpack.mjs <<'JS'
            import fs from "node:fs";
            import path from "node:path";

            const [asarPath, outDir] = process.argv.slice(2);
            const buf = fs.readFileSync(asarPath);
            const jsonLen = buf.readUInt32LE(12);
            const header = JSON.parse(buf.subarray(16, 16 + jsonLen).toString());
            const base = 8 + buf.readUInt32LE(4);

            const WAYLAND_GATE =
              'qt=process.platform==="linux"&&(process.env.XDG_SESSION_TYPE==="wayland"||!!process.env.WAYLAND_DISPLAY)';

            const data = [];
            let offset = 0;

            function walk(node, prefix) {
              for (const [name, entry] of Object.entries(node.files)) {
                const file = prefix + "/" + name;
                if (entry.files) {
                  walk(entry, file);
                  continue;
                }
                const start = base + Number(entry.offset);
                let bytes = buf.subarray(start, start + Number(entry.size));
                delete entry.integrity;
                delete entry.offset;
                entry.size = bytes.length;

                if (file.startsWith("/static/dist/") && file.endsWith(".node")) {
                  const target = outDir + file;
                  fs.mkdirSync(path.dirname(target), { recursive: true });
                  fs.writeFileSync(target, bytes);
                  entry.unpacked = true;
                  continue;
                }

                if (file.endsWith("/main.js")) {
                  const text = bytes.toString();
                  if (!text.includes(WAYLAND_GATE)) throw new Error("wayland gate not found");
                  bytes = Buffer.from(text.replace(WAYLAND_GATE, "qt=!1"));
                  entry.size = bytes.length;
                }

                entry.offset = String(offset);
                offset += bytes.length;
                data.push(bytes);
              }
            }

            walk(header, "");

            const json = Buffer.from(JSON.stringify(header));
            const pad = (4 - ((4 + json.length) % 4)) % 4;
            const payload = Buffer.alloc(4 + json.length + pad);
            payload.writeUInt32LE(json.length, 0);
            json.copy(payload, 4);
            const u32 = (value) => {
              const out = Buffer.alloc(4);
              out.writeUInt32LE(value, 0);
              return out;
            };
            const head = Buffer.concat([u32(4), u32(payload.length + 4), u32(payload.length), payload]);
            fs.writeFileSync(asarPath, Buffer.concat([head, ...data]));
            JS
            ${pkgs.nodejs}/bin/node unpack.mjs app.asar app.asar.unpacked
            rm unpack.mjs
            popd
            runHook postBuild
          '';

          installPhase = ''
            runHook preInstall
            install -d $out/lib/vesktop
            cp -r . $out/lib/vesktop/
            install -d $out/share/icons/hicolor/scalable/apps
            install -m644 ${finalAttrs.icon} $out/share/icons/hicolor/scalable/apps/vesktop.svg
            runHook postInstall
          '';

          postFixup = ''
            # Chromium picks the portal stream on Wayland, so the Hyprland
            # dialog makes the choice. The ozone flags keep native Wayland.
            install -d $out/bin
            cat > $out/bin/vesktop <<'EOF'
            #!/bin/sh
            # Chromium dlopens libEGL from the driver path, not from an ELF rpath.
            if [ -d /run/opengl-driver/lib ]; then
              LD_LIBRARY_PATH="/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
              export LD_LIBRARY_PATH
            fi
            if [ -n "''${WAYLAND_DISPLAY:-}" ]; then
              exec @out@/lib/vesktop/vesktop --enable-features=UseOzonePlatform,WebRTCPipeWireCapturer --ozone-platform=wayland --enable-wayland-ime "$@"
            fi
            exec @out@/lib/vesktop/vesktop "$@"
            EOF
            substituteInPlace $out/bin/vesktop --subst-var out
            chmod +x $out/bin/vesktop
          '';

          desktopItems = [
            (pkgs.makeDesktopItem {
              name = "vesktop";
              desktopName = "Vesktop";
              exec = "vesktop %U";
              icon = "vesktop";
              startupWMClass = "Vesktop";
              genericName = "Internet Messenger";
              keywords = [
                "discord"
                "vencord"
                "electron"
                "chat"
              ];
              categories = [
                "Network"
                "InstantMessaging"
                "Chat"
              ];
              mimeTypes = [
                "x-scheme-handler/discord"
              ];
            })
          ];

          meta = {
            description = "Alternative Discord client with Vencord built-in";
            homepage = "https://github.com/Vencord/Vesktop";
            changelog = "https://github.com/Vencord/Vesktop/releases/tag/v${finalAttrs.version}";
            license = lib.licenses.gpl3Only;
            sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
            mainProgram = "vesktop";
            platforms = [
              "x86_64-linux"
              "aarch64-linux"
            ];
          };
        })
      ) { };
    in
    {
      # Upstream ships no darwin tarball; darwin hosts keep nixpkgs' vesktop.
      packages = pkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.isLinux) {
        inherit vesktop;
      };
    };
}
