export const MIN_SLIDING_WINDOW = 100;
const COMPACTION_THRESHOLD = 5000;

type Event = { time: number; tokens: number };

/** Timestamped token events in a bounded, deterministic sliding window. */
export class SlidingWindow {
	readonly #events: Event[] = [];
	readonly windowMs: number;
	#windowStartIndex = 0;

	constructor(windowMs: number) {
		this.windowMs = windowMs;
	}

	record(tokens: number, now = Date.now()): void {
		if (tokens <= 0) return;
		this.#events.push({ time: now, tokens });
		if (this.#windowStartIndex >= COMPACTION_THRESHOLD) this.#compact();
	}

	getTps(now: number): number {
		if (this.#events.length === 0) return 0;
		const windowStart = now - this.windowMs;
		while (this.#windowStartIndex < this.#events.length && this.#events[this.#windowStartIndex].time < windowStart)
			this.#windowStartIndex++;
		if (this.#windowStartIndex >= this.#events.length) return 0;
		let tokens = 0;
		for (let i = this.#windowStartIndex; i < this.#events.length; i++) tokens += this.#events[i].tokens;
		if (tokens === 0) return 0;
		let spanStart = this.#events[this.#windowStartIndex].time;
		const first = this.#events[this.#windowStartIndex].time;
		const last = this.#events[this.#events.length - 1].time;
		if (first === last && this.#windowStartIndex > 0) spanStart = this.#events[this.#windowStartIndex - 1].time;
		const span = Math.max(now - spanStart, MIN_SLIDING_WINDOW);
		return (1000 * tokens) / span;
	}

	reset(): void {
		this.#events.length = 0;
		this.#windowStartIndex = 0;
	}

	get size(): number {
		return this.#events.length;
	}

	#compact(): void {
		if (this.#windowStartIndex === 0) return;
		this.#events.splice(0, this.#windowStartIndex);
		this.#windowStartIndex = 0;
	}
}
