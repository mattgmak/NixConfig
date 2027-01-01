import type { AssistantMessage } from "@earendil-works/pi-roam/v1/worker";
import { SlidingWindow } from "./sliding-window.ts";

export type CountStrategy = "direct" | "estimate";
export type TokenSnapshot = { readonly attempt: number; readonly message: AssistantMessage };
const TOKEN_REGEX = /\w+|[^\s\w]/g;

/** Measures streamed output from cumulative live assistant snapshots. */
export class TokenSpeedMeter {
	readonly #window: SlidingWindow;
	readonly #strategy: CountStrategy;
	#previous: TokenSnapshot | undefined;
	#attempt: number | undefined;
	#streaming = false;
	#total = 0;
	#startedAt = 0;
	#endedAt = 0;
	#lastTps = 0;
	#countedUsage = 0;

	constructor(strategy: CountStrategy = "estimate", windowMs = 1000) {
		this.#strategy = strategy;
		this.#window = new SlidingWindow(windowMs);
	}

	start(attempt: number, now = Date.now()): void {
		if (this.#streaming && this.#attempt === attempt) return;
		this.#attempt = attempt;
		this.#streaming = true;
		this.#previous = undefined;
		this.#total = 0;
		this.#startedAt = now;
		this.#endedAt = now;
		this.#lastTps = 0;
		this.#countedUsage = 0;
		this.#window.reset();
	}

	observe(snapshot: TokenSnapshot, now = Date.now()): void {
		if (!this.#streaming || this.#attempt !== snapshot.attempt) this.start(snapshot.attempt, now);
		const usage = snapshot.message.usage?.output ?? 0;
		if (this.#previous === undefined) {
			this.#previous = snapshot;
			this.#countedUsage = usage;
			return;
		}
		const providerDelta = usage - this.#countedUsage;
		if (providerDelta > 0) this.#record(providerDelta, now);
		else {
			const delta = contentDelta(this.#previous.message, snapshot.message);
			const count = this.#strategy === "estimate" ? estimateTokens(delta) : delta.length === 0 ? 0 : 1;
			this.#record(count, now);
		}
		this.#countedUsage = Math.max(this.#countedUsage, usage);
		this.#previous = snapshot;
		this.#lastTps = this.#window.getTps(now);
	}

	stop(now = Date.now(), finalMessage?: AssistantMessage): void {
		if (!this.#streaming) return;
		const usage = finalMessage?.usage?.output;
		if (usage !== undefined) this.reconcileTotal(usage);
		this.#streaming = false;
		this.#endedAt = now;
		this.#lastTps = this.#window.getTps(now);
	}

	/** Snaps the total to authoritative usage without inventing window events. */
	reconcileTotal(tokens: number): void {
		if (Number.isFinite(tokens) && tokens >= 0) this.#total = tokens;
	}

	get streaming(): boolean {
		return this.#streaming;
	}

	get total(): number {
		return this.#total;
	}

	get lastTps(): number {
		return this.#lastTps;
	}

	averageAt(now = Date.now()): number {
		const end = this.#streaming ? now : this.#endedAt;
		const elapsed = (end - this.#startedAt) / 1000;
		return elapsed <= 0 ? 0 : this.#total / elapsed;
	}

	#record(tokens: number, now: number): void {
		if (tokens <= 0) return;
		this.#total += tokens;
		this.#window.record(tokens, now);
		this.#lastTps = this.#window.getTps(now);
	}
}

export function estimateTokens(text: string): number {
	return text.match(TOKEN_REGEX)?.length ?? 0;
}

/** The newly appended text in cumulative content blocks, including tool arguments. */
export function contentDelta(before: AssistantMessage, after: AssistantMessage): string {
	const oldBlocks = before.content;
	const newBlocks = after.content;
	let delta = "";
	for (let index = 0; index < newBlocks.length; index++) {
		const oldText = blockText(oldBlocks[index]);
		const newText = blockText(newBlocks[index]);
		if (newText.startsWith(oldText)) delta += newText.slice(oldText.length);
		else {
			let prefix = 0;
			while (prefix < oldText.length && prefix < newText.length && oldText[prefix] === newText[prefix]) prefix++;
			delta += newText.slice(prefix);
		}
	}
	return delta;
}

function blockText(block: AssistantMessage["content"][number] | undefined): string {
	if (block === undefined) return "";
	if (block.type === "text") return block.text;
	if (block.type === "thinking") return block.thinking;
	if (block.type === "toolCall") return canonical({ name: block.name, arguments: block.arguments });
	return "";
}

function canonical(value: unknown): string {
	if (Array.isArray(value)) return `[${value.map(canonical).join(",")}]`;
	if (value !== null && typeof value === "object") {
		const record = value as Record<string, unknown>;
		return `{${Object.keys(record).sort().map((key) => `${JSON.stringify(key)}:${canonical(record[key])}`).join(",")}}`;
	}
	return JSON.stringify(value) ?? "null";
}
