import assert from "node:assert/strict";
import test from "node:test";
import { TokenSpeedMeter, contentDelta, estimateTokens } from "../engine.ts";
import { SlidingWindow } from "../sliding-window.ts";

const message = (text: string, output = 0, thinking = "") =>
	({ role: "assistant", content: [
		...(thinking ? [{ type: "thinking", thinking }] : []),
		{ type: "text", text },
	], usage: { output } }) as never;

test("sliding window expires old events and floors short spans", () => {
	const window = new SlidingWindow(1000);
	assert.equal(window.getTps(5000), 0);
	window.record(100, 10_000);
	assert.equal(window.getTps(10_500), 200);
	assert.equal(window.getTps(10_000), 1000);
	assert.equal(window.getTps(20_000), 0);
});

test("same-timestamp bursts include the preceding gap", () => {
	const window = new SlidingWindow(10_000);
	window.record(10, 1_000);
	window.record(100, 4_000);
	window.record(100, 4_000);
	assert.equal(window.getTps(4_010), (1000 * 210) / 3010);
});

test("provider usage deltas drive live tokens per second", () => {
	const meter = new TokenSpeedMeter("estimate");
	meter.start(1, 1_000);
	meter.observe({ attempt: 1, message: message("Hello", 2) }, 1_000);
	meter.observe({ attempt: 1, message: message("Hello world", 5) }, 1_100);
	assert.equal(meter.total, 3);
	assert.equal(meter.lastTps, 30);
	meter.stop(2_000, message("Hello world", 5));
	assert.equal(meter.total, 5);
	assert.equal(meter.averageAt(), 5);
});

test("estimate and direct strategies count fallback deltas", () => {
	const before = message("Hello");
	const after = message("Hello brave world");
	assert.equal(contentDelta(before, after), " brave world");
	assert.equal(estimateTokens(contentDelta(before, after)), 2);
	const estimated = new TokenSpeedMeter("estimate");
	estimated.start(1, 0);
	estimated.observe({ attempt: 1, message: before }, 0);
	estimated.observe({ attempt: 1, message: after }, 100);
	assert.equal(estimated.total, 2);
	const direct = new TokenSpeedMeter("direct");
	direct.start(1, 0);
	direct.observe({ attempt: 1, message: before }, 0);
	direct.observe({ attempt: 1, message: after }, 100);
	assert.equal(direct.total, 1);
});

test("final provider usage replaces an overestimate", () => {
	const meter = new TokenSpeedMeter("estimate");
	meter.start(1, 0);
	meter.observe({ attempt: 1, message: message("Hello") }, 0);
	meter.observe({ attempt: 1, message: message("Hello brave world") }, 100);
	assert.equal(meter.total, 2);
	meter.stop(200, message("Hello brave world", 1));
	assert.equal(meter.total, 1);
})

test("a new attempt resets the sliding window", () => {
	const meter = new TokenSpeedMeter();
	meter.start(1, 0);
	meter.observe({ attempt: 1, message: message("one", 1) }, 0);
	meter.observe({ attempt: 1, message: message("one two", 2) }, 100);
	meter.start(2, 200);
	meter.observe({ attempt: 2, message: message("new", 1) }, 200);
	assert.equal(meter.total, 0);
	assert.equal(meter.lastTps, 0);
});
