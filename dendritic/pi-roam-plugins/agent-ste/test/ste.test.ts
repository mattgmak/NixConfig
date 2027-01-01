import assert from "node:assert/strict";
import test from "node:test";
import { check, commitSubject, fileSubject, lint, newEngine, replySubject } from "../ste.ts";

test("STE engine reports approved-word violations and accepts clean prose", () => {
	const engine = newEngine();
	const found = lint(engine, "Utilize the cache.");
	assert.ok(found.some((violation) => violation.ruleId === "dictionary/not-approved-word"));
	assert.deepEqual(lint(engine, "Use the cache."), []);
});

test("write and reply subjects use the same rule engine", () => {
	const engine = newEngine();
	const subject = fileSubject("notes.md", "We must utilize it.");
	assert.ok(subject !== undefined);
	const result = check(engine, subject);
	assert.ok(result.hard.length > 0);
	assert.match(result.reason ?? "", /Rewrite the text/);
	assert.ok(replySubject("Use the cache.") !== undefined);
});

test("commit message extraction ignores file modes", () => {
	assert.equal(commitSubject("mkdir -m 755 tmp"), undefined);
	assert.equal(commitSubject('git commit -m "Use the cache"')?.text, "Use the cache");
});
