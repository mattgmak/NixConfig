import assert from "node:assert/strict";
import test from "node:test";
import { rawEntryText, transparentCheckpoint } from "../summary.ts";

const entry = (id: number, model: unknown[]) =>
	({ id, conversationId: 1, kind: id === 1 ? "pi.user" : "pi.assistant", model }) as never;

test("checkpoint is deterministic and keeps prose while removing thinking and routine output", () => {
	const messages = [
		{ role: "user", content: "Keep this exact prompt" },
		{
			role: "assistant",
			content: [
				{ type: "thinking", thinking: "secret reasoning" },
				{ type: "text", text: "Exact answer" },
				{ type: "toolCall", id: "call-1", name: "bash", arguments: { command: "printf hello" } },
			],
		},
		{ role: "toolResult", toolCallId: "call-1", toolName: "bash", isError: false, content: "hello\n" },
	] as never[];
	const input = { entries: [entry(1, [messages[0]]), entry(2, [messages[1]]), entry(3, [messages[2]])], messages, firstKept: 4, reason: "threshold" } as never;
	const one = transparentCheckpoint(input);
	const two = transparentCheckpoint(input);
	assert.equal(one, two);
	assert.match(one, /Keep this exact prompt/);
	assert.match(one, /Exact answer/);
	assert.match(one, /printf hello/);
	assert.doesNotMatch(one, /secret reasoning/);
	assert.ok(!one.includes("hello\n"));
	assert.match(one, /context_show_entry/);
});

test("raw entry recovery retains arguments, thinking and tool output", () => {
	const message = {
		role: "assistant",
		content: [
			{ type: "thinking", thinking: "full reasoning" },
			{ type: "toolCall", id: "call-2", name: "read", arguments: { path: "src/app.ts" } },
		],
	} as never;
	const text = rawEntryText(entry(8, [message]));
	assert.match(text, /full reasoning/);
	assert.ok(text.includes("src/app.ts"));
});

test("context edits do not resurrect replaced message content", () => {
	const original = { role: "user", content: "old secret" } as never;
	const replacement = { role: "user", content: "replacement" } as never;
	const input = {
		entries: [entry(1, [original])],
		messages: [replacement],
		firstKept: 2,
		reason: "manual",
	} as never;
	const text = transparentCheckpoint(input);
	assert.match(text, /replacement/);
	assert.doesNotMatch(text, /old secret/);
});
