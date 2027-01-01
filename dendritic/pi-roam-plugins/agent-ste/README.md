# Simplified Technical English policy

Pi Roam port of the ASD-STE100 lint and write gate, with one ordered request policy:

1. Redact secrets and sensitive file reads.
2. Compress eligible tool output deterministically.
3. Block hard STE violations in write, edit, and commit-message calls.

`ste_lint` checks prose without changing it. The policy transforms only the request copy; raw transcript entries remain intact. The compiled STE runtime is staged from the `agent-ste` submodule during Nix activation, not from an untracked local build.

Run `npm test` for policy and real-engine tests with the compiled runtime in place. The Nix-built `agent-ste-plugin` package stages that runtime. The runtime is not committed. The plugin needs `pi.harness`.
