# vtmux drop-in: Rust reimplementation of tmux 3.8 with tmux parity.
# argv[0] tmux keeps socket paths and `tmux -V` output unchanged.
{ inputs, ... }:
{
  flake.vtmuxOverlay =
    final: _:
    # Droid (aarch64-linux) keeps the real tmux. The vtmux zig build under
    # qemu emulation dominates the droid gen build.
    if final.stdenv.hostPlatform.isLinux && !final.stdenv.hostPlatform.isx86_64 then { } else
    let
      system = final.stdenv.hostPlatform.system;
      vt = inputs.vtmux.packages.${system}.vtmux;
      # vtmux Cargo.toml requires rustc 1.99.1; the nixpkgs pin ships 1.99.0.
      # Patch release gap only, so relax the declared rust-version instead.
      vt-patched = vt.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace Cargo.toml \
            --replace-fail 'rust-version = "1.99.1"' 'rust-version = "1.99.0"'
        '';
      });
    in
    {
      tmux = final.symlinkJoin {
        name = "vtmux-as-tmux-${vt.version}";
        paths = [ vt-patched ];
        postBuild = "ln -s vtmux $out/bin/tmux";
        meta = vt.meta // {
          mainProgram = "tmux";
        };
        # nixos/modules/config/terminfo.nix reads tmux.terminfo; vtmux has none.
        terminfo = final.runCommand "tmux-terminfo" { nativeBuildInputs = [ final.ncurses ]; } ''
          mkdir -p $out/share/terminfo/t
          infocmp -1 tmux-256color | tic -o $out/share/terminfo/ -
        '';
      };
    };
}
