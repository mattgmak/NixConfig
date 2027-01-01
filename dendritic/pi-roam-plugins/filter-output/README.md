# Sensitive output redaction

Redacts common credential formats, bearer tokens, database URL passwords, private keys, and sensitive file reads before text reaches the model.

The ordered policy lives in `agent-ste`; this plugin exports the redaction library and remains installable as a Pi Roam plugin. Redaction is idempotent and does not rewrite raw transcript entries.

Run the policy tests in `../agent-ste/test/` for integration coverage.
