# Strix Halo package power limits. The out-of-tree ryzen_smu driver exposes the
# SMU PM table; ryzenadj writes limits into it. Build it against the host kernel.
_:
let
  version = "0.1.7";
  rev = "d2983668300dd2a598e5a7dc40e71ce0678cc270";
in
{
  flake.nixosModules.ryzenSmu =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      kernel = config.boot.kernelPackages.kernel;
      ryzen_smu = pkgs.stdenv.mkDerivation {
        pname = "ryzen_smu";
        inherit version;
        __structuredAttrs = true;
        strictDeps = true;
        enableParallelBuilding = true;
        src = pkgs.fetchFromGitHub {
          owner = "amkillam";
          repo = "ryzen_smu";
          inherit rev;
          hash = "sha256-OmEoycRO3hGkqueLa0i6AzmwMEbdkkPrwJkMyYxOTek=";
        };
        nativeBuildInputs = kernel.moduleBuildDependencies;
        makeFlags = config.boot.kernelPackages.kernelModuleMakeFlags ++ [
          "KERNEL_BUILD=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
          "INSTALL_MOD_PATH=${placeholder "out"}"
          "INSTALL_MOD_DIR=kernel/drivers/platform/x86"
        ];
        buildPhase = ''
          runHook preBuild
          make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$PWD "''${makeFlags[@]}" modules
          runHook postBuild
        '';
        installPhase = ''
          runHook preInstall
          make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$PWD "''${makeFlags[@]}" modules_install
          runHook postInstall
        '';
        meta = {
          description = "AMD Ryzen SMU command driver";
          homepage = "https://github.com/amkillam/ryzen_smu";
          license = lib.licenses.gpl2Only;
        };
      };
    in
    {
      boot.extraModulePackages = [ ryzen_smu ];
      boot.kernelModules = [ "ryzen_smu" ];

      systemd.services.ryzen-power-limit = {
        description = "Set Strix Halo package power limits";
        after = [ "systemd-modules-load.service" ];
        wants = [ "systemd-modules-load.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          ${pkgs.ryzenadj}/bin/ryzenadj \
            --stapm-limit=120000 \
            --fast-limit=160000 \
            --slow-limit=140000
        '';
      };
    };
}
