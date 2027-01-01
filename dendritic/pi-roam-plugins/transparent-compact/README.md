# Transparent compact Pi

Deterministic Pi Roam compaction through Durable's `beforeCompact` hook. No summarization model is called.

The checkpoint keeps user and assistant prose, bounded tool-call signatures, and error lines. It omits thinking and routine tool output. Raw entries remain recoverable with `context_list_entries`, `context_search`, and paged `context_show_entry`, including fork parent history.

Run `npm test` for the pure checkpoint tests. The plugin requires `pi.harness`.
