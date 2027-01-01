import assert from "node:assert/strict";
import test from "node:test";
import { annotateFilesResult, normalizeFilesPath, sanitizeDiagnostic } from "../codegraph.ts";

test("file paths become project-relative POSIX prefixes", () => {
	assert.equal(normalizeFilesPath("/workspace/src/components", "/workspace"), "src/components");
	assert.equal(normalizeFilesPath("src/components", "/workspace"), "src/components");
	assert.equal(normalizeFilesPath("/workspace", "/workspace"), undefined);
});

test("empty file results explain the path filter", () => {
	const result = annotateFilesResult("No files found matching the criteria.", "src/nope");
	assert.match(result, /root-relative POSIX prefix/);
	assert.match(result, /src\/nope/);
});

test("diagnostics redact credentials and remain bounded", () => {
	const redacted = sanitizeDiagnostic("API_KEY=secret Bearer abc123 --token=secret");
	assert.doesNotMatch(redacted, /secret|abc123/);
	assert.equal(sanitizeDiagnostic("x".repeat(1100)).length, 1003);
});
