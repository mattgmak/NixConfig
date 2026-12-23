{
  flake.homeModules.lazygit =
    { pkgs, lib, ... }:
    {
      home.packages = [ pkgs.hunk ];
      xdg.configFile."hunk/config.toml".text = ''
        theme = "terminal"
      '';
      programs.lazygit = {
        enable = true;
        # zsh/bash/fish integrations follow the enable flag of each shell.
        # nushell defines l in config/config.nu, which also sets SHELL=bash.
        shellWrapperName = "l";
        enableNushellIntegration = false;
        settings = {
          keybinding = {
            # universal = {
            # };
          };
          gui = {
            scrollHeight = 10;
          };
          git = {
            ignoreWhitespaceInDiffView = true;
            diffRenderers = [
              {
                colorArg = "always";
                command = "delta --paging=never --line-numbers --hunk-header-style=omit";
              }
              {
                name = "hunk";
                colorArg = "always";
                command = "hunk pager";
              }
            ];
          };
          os = {
            open = if pkgs.stdenv.hostPlatform.isDarwin then "open {{filename}}" else "xdg-open {{filename}}";
            openLink = if pkgs.stdenv.hostPlatform.isDarwin then "open {{link}}" else "xdg-open {{link}}";
            edit = "nvim {{filename}}";
            editAtLine = "nvim {{filename}} -c 'call cursor({{line}}, 0)'";
            editAtLineAndWait = "nvim {{filename}} -c 'call cursor({{line}}, 0)'";
            editInTerminal = true;
            openDirInEditor = "nvim {{dir}}";
            # The built-in clipboard calls xclip or wl-copy, and both exit 1 on a
            # headless host. Route the text to the ssh client instead.
            copyToClipboardCmd =
              if pkgs.stdenv.hostPlatform.isDarwin then
                ""
              else
                "printf '%s' {{text}} | ${lib.getExe pkgs.tmuxBridge} copy";
            # edit = "${cursorOpenCmd} {{filename}}";
            # editAtLine = "${cursorOpenCmd} {{filename}}:{{line}}";
            # editAtLineAndWait = "${cursorOpenCmd} {{filename}}:{{line}}";
            # editInTerminal = false;
            # openDirInEditor = "${cursorOpenCmd} {{dir}}";
          };
        };
      };
    };
}
