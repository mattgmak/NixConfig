# CodeGraph code intelligence

Pi Roam worker tools for a local CodeGraph index: `codegraph_search`, `codegraph_callers`, `codegraph_callees`, `codegraph_impact`, `codegraph_explore`, `codegraph_node`, `codegraph_status`, and `codegraph_files`.

Each call starts a short-lived `codegraph serve --mcp --path <project>` stdio session. The session cwd defaults to `api.env.cwd`; an absolute `projectPath` can select another initialized project. The executable defaults to `codegraph` on `PATH`. Set `CODEGRAPH_BIN` to an absolute Nix store path when needed.

The adapter bounds diagnostics, redacts credential-like values, honors cancellation, and times out after 20 seconds. It does not index files itself. Run `codegraph init -i` in the project first. `npm test` covers path and diagnostic helpers without starting a server.
