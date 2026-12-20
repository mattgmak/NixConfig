_:
{
  flake.nixosModules.orca-slicer =
    { pkgs, ... }:
    {
      # The AppImage bundles its own Mesa libs, so it cannot load the NVIDIA driver.
      # The nixpkgs build with the GL workaround renders through Vulkan (zink) instead.
      environment.systemPackages = [
        (pkgs.orca-slicer.override { withNvidiaGLWorkaround = true; })
        pkgs.nanum # for fixing https://github.com/OrcaSlicer/OrcaSlicer/issues/11641
      ];
    };
}
