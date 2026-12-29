# Abyss Jellyfin theme overlay — https://github.com/AumGupta/abyss-jellyfin
# Patches jellyfin-web with pinned CSS and Spotlight loader assets.
_:
{
  flake.abyssJellyfinOverlay =
    _final: prev:
    let
      # Abyss v1.2.3 supports Jellyfin 12 and uses the Spotlight loader.
      abyssSrc = prev.fetchFromGitHub {
        owner = "AumGupta";
        repo = "abyss-jellyfin";
        rev = "97f872d6e940be224d7a84cbc8a736f42fdd2edd";
        hash = "sha256-tzXgVk1HKiBi5BAibD8LjJ/qTBEEGZjDEpV1LIOyeVg=";
      };
    in
    {
      inherit abyssSrc;

      jellyfin-web = prev.jellyfin-web.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''

          # ---- Abyss Jellyfin theme integration ----

          echo "abyss-jellyfin: injecting CSS into index.html"
          # Inject pinned Abyss CSS before </head> so theme overrides win.
          sed -i 's|</head>|<link rel="stylesheet" href="https://cdn.jsdelivr.net/gh/AumGupta/abyss-jellyfin@v1.2.3/abyss.css"></head>|' \
            "$out/share/jellyfin-web/index.html"

          echo "abyss-jellyfin: deploying spotlight files"
          mkdir -p "$out/share/jellyfin-web/ui"
          cp ${abyssSrc}/scripts/spotlight/spotlight.html "$out/share/jellyfin-web/ui/"
          cp ${abyssSrc}/scripts/spotlight/spotlight.css  "$out/share/jellyfin-web/ui/"
          cp ${abyssSrc}/scripts/spotlight/spotlight-loader.js "$out/share/jellyfin-web/ui/"

          # Inject Spotlight loader before </body>.
          sed -i 's|</body>|<script src="ui/spotlight-loader.js" data-abyss-spotlight></script></body>|' \
            "$out/share/jellyfin-web/index.html"
        '';
      });
    };
}
