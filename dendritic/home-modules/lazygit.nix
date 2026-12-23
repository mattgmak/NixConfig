{
  flake.homeModules.lazygit =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      hasStylix = config.lib ? stylix;
      tomlFormat = pkgs.formats.toml { };
      colors = config.lib.stylix.colors;
      h = config.lib.stylix.colors.withHashtag;
      digits = builtins.listToAttrs (
        lib.imap0 (i: d: {
          name = d;
          value = i;
        }) (lib.stringToCharacters "0123456789abcdef")
      );
      pairToInt =
        pair: digits.${builtins.substring 0 1 pair} * 16 + digits.${builtins.substring 1 1 pair};
      byte =
        n:
        builtins.elemAt (lib.stringToCharacters "0123456789abcdef") (builtins.div n 16)
        + builtins.elemAt (lib.stringToCharacters "0123456789abcdef") (n - builtins.div n 16 * 16);
      # Blend a Stylix base color into a surface at the given ratio.
      blend =
        fg: bg: ratio:
        let
          channels =
            name:
            let
              split = c: [
                (pairToInt (builtins.substring 0 2 c))
                (pairToInt (builtins.substring 2 2 c))
                (pairToInt (builtins.substring 4 2 c))
              ];
            in
            split colors.${name};
          fgC = channels fg;
          bgC = channels bg;
          mix = i: builtins.floor (builtins.elemAt fgC i * ratio + builtins.elemAt bgC i * (1 - ratio) + 0.5);
        in
        "#" + byte (mix 0) + byte (mix 1) + byte (mix 2);
      syntaxScopes = {
        source = h.base05;
        comment = h.base03;
        "punctuation.definition.comment" = h.base03;
        "string.comment" = h.base03;
        keyword = h.base0E;
        storage = h.base0E;
        "keyword.control" = h.base0E;
        "storage.type" = h.base0E;
        "storage.modifier" = h.base0E;
        "keyword.operator" = h.base0C;
        "keyword.operator.new" = h.base0E;
        "keyword.operator.expression" = h.base0E;
        "keyword.operator.logical" = h.base0E;
        string = h.base0B;
        "punctuation.definition.string" = h.base0B;
        "string.template" = h.base0B;
        "markup.inline.raw" = h.base0B;
        "markup.inserted" = h.base0B;
        "string.regexp" = h.base0C;
        "constant.character.escape" = h.base0C;
        constant = h.base09;
        "constant.numeric" = h.base09;
        "constant.language" = h.base09;
        "constant.character" = h.base09;
        "support.constant" = h.base09;
        variable = h.base08;
        "variable.other" = h.base08;
        "variable.parameter" = h.base08;
        "variable.language" = h.base08;
        "entity.name.tag" = h.base08;
        "markup.deleted" = h.base08;
        invalid = h.base08;
        "entity.name.function" = h.base0D;
        "support.function" = h.base0D;
        "variable.function" = h.base0D;
        "meta.function-call entity.name.function" = h.base0D;
        "markup.heading" = h.base0D;
        "entity.name.type" = h.base0A;
        "entity.name.class" = h.base0A;
        "entity.name.namespace" = h.base0A;
        "entity.other.inherited-class" = h.base0A;
        "support.type" = h.base0A;
        "support.class" = h.base0A;
        "entity.other.attribute-name" = h.base0A;
        punctuation = h.base05;
      };
      hunkSettings = {
        theme = "stylix";
        themes.stylix = {
          base = "github-dark-default";
          label = "Stylix";
          background = h.base00;
          panel = h.base01;
          panelAlt = h.base02;
          border = h.base03;
          accent = h.base0D;
          accentMuted = blend "base0D" "base01" 0.25;
          text = h.base05;
          muted = h.base04;
          addedBg = blend "base0B" "base00" 0.18;
          removedBg = blend "base08" "base00" 0.18;
          movedAddedBg = blend "base0D" "base00" 0.18;
          movedRemovedBg = blend "base0E" "base00" 0.18;
          contextBg = h.base00;
          addedContentBg = blend "base0B" "base00" 0.35;
          removedContentBg = blend "base08" "base00" 0.35;
          contextContentBg = h.base01;
          addedSignColor = h.base0B;
          removedSignColor = h.base08;
          lineNumberBg = h.base00;
          lineNumberFg = h.base04;
          selectedHunk = blend "base0D" "base02" 0.25;
          badgeAdded = h.base0B;
          badgeRemoved = h.base08;
          badgeNeutral = h.base04;
          fileNew = h.base0B;
          fileDeleted = h.base08;
          fileRenamed = h.base0D;
          fileModified = h.base0A;
          fileUntracked = h.base0C;
          noteBorder = h.base0D;
          noteBackground = h.base01;
          noteTitleBackground = h.base02;
          noteTitleText = h.base05;
          syntax_scopes = syntaxScopes;
        };
      };
    in
    {
      home.packages = [ pkgs.hunk ];
      xdg.configFile."hunk/config.toml".source = tomlFormat.generate "hunk-config.toml" (
        if hasStylix then hunkSettings else { theme = "terminal"; }
      );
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
                name = "hunk";
                colorArg = "always";
                command = "hunk pager";
              }
              {
                name = "delta";
                colorArg = "always";
                command = "delta --paging=never --line-numbers --hunk-header-style=omit";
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
