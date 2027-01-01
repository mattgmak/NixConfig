import assert from "node:assert/strict";
import test from "node:test";
import { compressText } from "../compress.ts";
import { redactText } from "../redact.ts";
import { policyMessages } from "../policy.ts";

const token = `zpka_${"a".repeat(32)}_${"b".repeat(8)}`;
const textAt = (value: unknown, index = 0): string =>
	(value as { content: { text: string }[] }).content[index].text;

test("redaction covers token formats and is stable", () => {
	assert.equal(redactText(`before ${token} after`), "before [MEWS_TOKEN_REDACTED] after");
	const once = redactText(`token=${"a".repeat(24)}`);
	assert.equal(redactText(once), once);
});

test("policy redacts before compression and leaves the input message untouched", () => {
	const lines = Array.from({ length: 120 }, (_, index) => `row ${index} ${"x".repeat(100)}`);
	lines[0] = `token ${token}`;
	lines[60] = "ERROR: database failed";
	const message = {
		role: "toolResult",
		toolCallId: "call-1",
		toolName: "bash",
		isError: false,
		content: [{ type: "text", text: lines.join("\n") }],
	} as never;
	const original = textAt(message);
	const [updated] = policyMessages([message]);
	assert.notEqual(updated, message);
	assert.equal(textAt(message), original);
	const text = textAt(updated);
	assert.ok(text.includes("[MEWS_TOKEN_REDACTED]"));
	assert.ok(!text.includes(token));
	assert.ok(text.includes("ERROR: database failed"));
	assert.ok(text.length < original.length);
});

test("read, edit and write output is never compressed", () => {
	const text = `${"line\n".repeat(2000)}`;
	for (const name of ["read", "edit", "write", "mcp__files__read"]) {
		assert.equal(compressText(text, name), text);
	}
});

test("small or non-winning output is retained", () => {
	assert.equal(compressText("short output", "bash"), "short output");
	const text = `${"x".repeat(1100)}\n`;
	assert.equal(compressText(text, "bash"), text);
});

test("sensitive read paths are replaced without reading or mutating raw content", () => {
	const message = {
		role: "assistant",
		content: [{ type: "toolCall", id: "call-2", name: "read", arguments: { path: ".env" } }],
	} as never;
	const result = {
		role: "toolResult",
		toolCallId: "call-2",
		toolName: "read",
		isError: false,
		content: [{ type: "text", text: `SECRET=${token}` }],
	} as never;
	const updated = policyMessages([message, result])[1];
	assert.equal(textAt(updated), "[Contents of .env redacted for security]");
	assert.equal(textAt(result), `SECRET=${token}`);
});
