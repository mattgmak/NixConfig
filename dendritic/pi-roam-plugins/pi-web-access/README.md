# Web search and content access

Stable `web_search`, `fetch_content`, `get_search_content`, and `source_check` tools backed by Pi Roam's `web_access` MCP server. The adapter uses Durable nested calls, so provider validation, cancellation, stored response ids, and source citations stay in the MCP implementation.

Set `PI_WEB_ACCESS_MCP_NAMESPACE` if the server alias changes; the default is `mcp__web_access`. The Nix configuration supplies the standalone MCP executable and persistent transport. Credentials remain in Pi Roam Secrets or the provider's approved environment, never in this plugin.

Run `npm test` for result formatting. Requires `pi.harness` and `pi.mcp`.
