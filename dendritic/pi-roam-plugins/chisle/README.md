# Deterministic output compression

Deterministic, model-free compression for an explicit safe tool allowlist. It strips ANSI formatting, minifies JSON, collapses repeated/progress lines, and elides large middle sections while salvaging error lines.

Read, edit, write, notebook, patch, and unknown tools are never compressed. If compression does not save at least 64 characters, the original is retained. Exceptions fail open. Raw transcript history is the recovery copy; no spill files or dedup state are used.

The ordered policy lives in `agent-ste`; this plugin exports the compression library.
