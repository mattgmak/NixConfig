import assert from "node:assert/strict";
import test from "node:test";
import { nestedResultText } from "../delegate.ts";

test("nested text and structured results retain their content", () => {
	assert.equal(nestedResultText({ structuredOutput: "results" }), "results");
	assert.equal(nestedResultText({ structuredOutput: { responseId: "r1" } }), '{"responseId":"r1"}');
});

test("diagnostics are used when no result content exists", () => {
	assert.equal(nestedResultText({ diagnostics: [{ message: "provider unavailable" }] }), "provider unavailable");
	assert.match(nestedResultText({}), /no content/);
});
