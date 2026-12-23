{
  perSystem =
    { pkgs, ... }:
    let
      version = "0.1.1";
      srcDir = ../../vendor/d7omdev/stashd;

      # Qt 6 Quick window and cursor popup (miqt / cgo) plus the Go daemon.
      # QML import paths and Qt libs are set by the wrapper because the UI
      # probes QML_IMPORT_PATH for org/kde/layershell at runtime.
      qtDeps = with pkgs; [
        qt6.qtbase
        qt6.qtdeclarative
        qt6.qtsvg
        qt6.qtwayland
      ];

      runtimeLibs =
        qtDeps
        ++ (with pkgs; [
          kdePackages.layer-shell-qt
          libx11
          libxfixes
          libGL
          libxkbcommon
          wayland
        ]);

      runtimeTools = with pkgs; [
        wl-clipboard
        wtype
        xclip
        xdotool
      ];

      qmlDirs = pkgs.lib.concatStringsSep ":" [
        "${pkgs.qt6.qtdeclarative}/lib/qt-6/qml"
        "${pkgs.qt6.qtwayland}/lib/qt-6/qml"
        "${pkgs.kdePackages.layer-shell-qt}/lib/qt-6/qml"
      ];

      pluginDirs = pkgs.lib.concatStringsSep ":" (map (p: "${p}/lib/qt-6/plugins") qtDeps);

      stashd = pkgs.buildGoModule {
        pname = "stashd";
        inherit version;
        src = srcDir;
        vendorHash = "sha256-a7vNN9mhkx+cH/mmJeJa0Ykhm6CfIYc4LplO79Lubp4=";
        subPackages = [
          "cmd/stashd"
          "cmd/stashd-ui"
        ];
        env.CGO_ENABLED = 1;
        nativeBuildInputs = with pkgs; [
          pkg-config
          makeWrapper
        ];
        buildInputs =
          qtDeps
          ++ (with pkgs; [
            libx11
            libxfixes
          ]);
        doCheck = false;
        dontWrapQtApps = true;
        ldflags = [
          "-s"
          "-w"
          "-X"
          "main.version=${version}"
        ];
        postFixup = ''
          for bin in stashd stashd-ui; do
            wrapProgram "$out/bin/$bin" \
              --prefix PATH : ${pkgs.lib.makeBinPath runtimeTools} \
              --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath runtimeLibs} \
              --prefix QML_IMPORT_PATH : "${qmlDirs}" \
              --prefix QT_PLUGIN_PATH : "${pluginDirs}"
          done
        '';
        meta = with pkgs.lib; {
          description = "Clipboard manager with a popup at the cursor";
          homepage = "https://github.com/d7omdev/stashd";
          license = licenses.mit;
          mainProgram = "stashd";
          platforms = platforms.linux;
        };
      };
    in
    {
      packages.stashd = stashd;
    };
}
