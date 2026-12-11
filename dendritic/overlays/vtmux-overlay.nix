# vtmux drop-in: Rust reimplementation of tmux 3.8 with tmux parity.
# argv[0] tmux keeps socket paths and `tmux -V` output unchanged.
{ inputs, ... }:
{
  flake.vtmuxOverlay = final: _: {
    tmux = inputs.vtmux.packages.${final.stdenv.hostPlatform.system}.vtmux-as-tmux;
  };
}
