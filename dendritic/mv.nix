{ inputs, self, ... }:
{
  perSystem =
    { system, ... }:
    {
      legacyPackages =
        let
          mv = inputs.multiverse.lib.mkMultiverse {
            inherit system;
            config.allowUnfree = true;
          };
          mv-homelab = inputs.multiverse.lib.mkMultiverse {
            inherit system;
            config.allowUnfree = true;
            overlays = [
              inputs.copyparty.overlays.default
              self.copypartyWrapperOverlay
              self.abyssJellyfinOverlay
            ];
          };
          # nix-on-droid takes a plain pkgs; no nixpkgs.overlays hook exists in
          # the droid config, so bake common-overlays in.
          mv-droid = inputs.multiverse.lib.mkMultiverse {
            inherit system;
            config.allowUnfree = true;
            overlays = self.common-overlays.${system};
          };
        in
        {
          mv = {
            unstable = mv.daysBehind "2026-08-13" 14;
            vr = mv.daysBehind "2026-08-13" 14;
            # Croc 11.6.5: v11.6.0 fixes the late-probe crash (schollz/croc#1396).
            # TODO: drop once the nixpkgs pin ships croc 11.6.5 or newer.
            croc = mv.at "2026-11-15";
            # bun 1.4.4: 1.4.2 embeds the revoked emSign ECC Root CA - G3.
            # TODO: drop once the nixpkgs pin ships bun 1.4.4 or newer.
            bun = mv.at "2026-11-15";
            # vesktop 1.7.2: the nixpkgs pin has 1.6.7.
            # TODO: drop once the nixpkgs pin ships vesktop 1.7.2 or newer.
            vesktop = mv.at "2026-12-10";
            # orca-slicer 2.5.3: the nixpkgs pin ships 2.4.2.
            # TODO: drop once the nixpkgs pin ships orca-slicer 2.5.3 or newer.
            orca = mv.at "2026-12-10";
            # hunk 0.26: OSC 1717 diff line metadata keeps Hunk rendering while
            # LazyGit stages hunks and lines. The nixpkgs pin ships hunk 0.20.1.
            # TODO: drop once the nixpkgs pin ships hunk 0.26 or newer.
            hunk = mv.at "2026-12-16";
            # lazygit 0.68: reads OSC 1717 metadata and stages from Hunk rows.
            # The nixpkgs pin ships lazygit 0.64.1.
            # TODO: drop once the nixpkgs pin ships lazygit 0.68 or newer.
            lazygit = mv.at "2026-12-16";
            # Tailscale 1.106.7 needs Go 1.27.4; the nixpkgs pin has Go 1.26.10.
            # TODO: drop once nixpkgs ships tailscale 1.106.7.
            tailscale = mv.at "2026-12-30";
            # Linux 7.4: kernel perf A/B and gfx1151 pipe1 freeze gate.
            # TODO: drop once the nixpkgs pin ships kernel 7.4 or newer.
            linux = mv.at "08188e72276848880a783b2a36619fe3766f3173";
            homelab = (mv-homelab.daysBehind "2026-11-11" 14) // {
              jellyfin = mv-homelab.version "jellyfin" "12.4";
            };
            droid = mv-droid.daysBehind "2026-08-13" 14;
          };
        };
    };
}
