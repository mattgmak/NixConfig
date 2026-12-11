# vtmux drop-in: Rust reimplementation of tmux 3.8 with tmux parity.
# argv[0] tmux keeps socket paths and `tmux -V` output unchanged.
{ inputs, ... }:
{
  flake.vtmuxOverlay = final: _: {
    tmux =
      let
        vt = inputs.vtmux.packages.${final.stdenv.hostPlatform.system}.vtmux-as-tmux;
      in
      # nixos/modules/config/terminfo.nix reads tmux.terminfo; vtmux has none.
      vt
      // {
        terminfo =
          final.runCommand "tmux-terminfo"
            {
              nativeBuildInputs = [ final.ncurses ];
            }
            ''
              mkdir -p $out/share/terminfo/t
              infocmp -1 tmux-256color | tic -o $out/share/terminfo/ -
            '';
      };
  };
}
