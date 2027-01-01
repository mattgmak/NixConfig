# Live token speed

Shows live output tokens per second in the composer footer. The meter watches `AgentConversation` live views, uses provider output-token deltas when available, and falls back to estimate or direct content counting.

The sliding window is 1000 ms with a 100 ms minimum span. Final usage reconciles the average after streaming. Run `npm test` for deterministic engine tests. Requires `pi.transcript`.
