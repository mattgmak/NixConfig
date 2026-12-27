let
  keys = (import ../dendritic/ssh-keys.nix).flake.sshKeys;
  inherit (keys) AgentAge Droid Goofeus GoofyDesky GoofyDeskyRoot GoofyEnvy MacMini MacMiniHost Ramsay RamsayAgent RamsayAgentSsh;
  piRecipients = [ Droid GoofyDesky GoofyEnvy Goofeus AgentAge MacMini Ramsay RamsayAgent RamsayAgentSsh ];
in
{
  # Encrypted private key for AgentAge (agent@Goofeus). Decryptable by Goofeus host
  # key (root) + GoofyDesky; placed owner=agent so HM age.identityPaths can use it.
  "agent-age-key.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDeskyRoot
    ];
  };
  # Encrypted private key for RamsayAgent (agent@Ramsay).
  "agent-ramsay-age-key.age" = {
    armor = true;
    publicKeys = [
      Ramsay
      GoofyDeskyRoot
    ];
  };
  # Crypt hash for the agent@Ramsay account password.
  "agent-password.age" = {
    armor = true;
    publicKeys = [
      Ramsay
      GoofyDeskyRoot
    ];
  };

  "cloudflare-caddy.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "copyparty-goofy-pass.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
      GoofyDeskyRoot
      GoofyEnvy
      Ramsay
    ];
  };

  "glance-env.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "donetick-jwt.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "dawarich-db-env.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "dawarich-app-env.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "trek-env.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "trek-tailscale-auth.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "transmission-pia-vpn.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  "radicale-htpasswd.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
      GoofyEnvy
    ];
  };

  "restic-password.age" = {
    armor = true;
    publicKeys = [
      Ramsay
      Goofeus
      GoofyDesky
    ];
  };

  "restic-b2-env.age" = {
    armor = true;
    publicKeys = [
      Ramsay
      Goofeus
      GoofyDesky
    ];
  };

  "restic-b2-ramsay-env.age" = {
    armor = true;
    publicKeys = [
      Ramsay
      Goofeus
      GoofyDesky
    ];
  };

  "opencode-api-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "openrouter-api-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "mercury-ai-token.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "context7-api-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "github-mcp-token.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "immich-mcp-api-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  # Key for the MCP OAuth encrypted-file store. Script: scripts/make-pi-oauth-key.sh.
  "pi-mcp-adapter-oauth-file-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "cline-api-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "deepseek-api-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  # Hugging Face read token, for gated model downloads.
  "hf-token.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "commandcode-api-key.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  # Simulator endpoints on MacMini. Every host may drive them, so each host
  # key is a recipient. MacMiniHost is the key that agenix can decrypt with.
  "argent-server-token.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "manzanasd-auth-token.age" = {
    armor = true;
    publicKeys = piRecipients ++ [ MacMiniHost ];
  };

  "hermes-env.age" = {
    armor = true;
    publicKeys = piRecipients;
  };

  "hermes-trek-mcp-oauth.age" = {
    armor = true;
    publicKeys = piRecipients;
  };

  # Web dashboard bearer token read by the gateway media auth in hermes.nix.
  "hermes-dashboard-session-token.age" = {
    armor = true;
    publicKeys = piRecipients;
  };

  # Credentials for the alt Hermes tenant. The file starts as a copy of
  # hermes-env.age; replace it with the private profile's own tokens and
  # HERMES_WEBUI_PASSWORD.
  "hermes-env-alt.age" = {
    armor = true;
    publicKeys = piRecipients;
  };

  # HUI+ bridge-to-plugin secrets: one per Hermes tenant.
  "hui-plugin-secret.age" = {
    armor = true;
    publicKeys = piRecipients;
  };

  "hui-plugin-secret-alt.age" = {
    armor = true;
    publicKeys = piRecipients;
  };

  "nix-builder-goofydesky.age" = {
    armor = true;
    publicKeys = [
      GoofyDesky
      GoofyDeskyRoot
    ];
  };

  "nix-builder-goofeus.age" = {
    armor = true;
    publicKeys = [
      Goofeus
      GoofyDesky
    ];
  };

  # Nix signing key for ramsay.dab-octatonic.ts.net. Generated on Ramsay with
  # `nix key generate-secret --key-name ramsay.dab-octatonic.ts.net`; public half
  # is flake.builderSites.ramsay.nixPublicKey.
  "nix-builder-ramsay.age" = {
    armor = true;
    publicKeys = [
      Ramsay
      GoofyDeskyRoot
    ];
  };
}
