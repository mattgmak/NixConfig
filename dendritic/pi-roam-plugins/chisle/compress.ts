/**
 * Deterministic, model-free output compression. It is a safe subset of Chisle:
 * no filesystem spill, no dedup state, and no throws. The raw transcript remains
 * the recovery copy, so compression never destroys the only original.
 */

const SCRUB_MIN = 1024;
const MIN_WIN = 64;
const DEFAULT_MAX_CHARS = 8000;
const DEFAULT_HEAD_LINES = 60;
const DEFAULT_TAIL_LINES = 40;
const MAX_SALVAGED = 12;
const MAX_SALVAGE_LINE = 300;

const neverCompress = new Set([
	"read", "edit", "write", "multiedit", "notebookedit", "notebookread",
	"view", "create", "str_replace", "insert", "patch", "apply_patch",
	"notebook_write", "notebook_edit", "todowrite", "todoread",
]);
const allowed = new Set([
	"bash", "shell", "agent", "task", "webfetch", "web_fetch", "websearch",
	"web_search", "grep", "glob", "list",
]);

const salvagePattern = /(?<![A-Za-z0-9])(?:err!|(?:error|fail(ed|ure|ing)?|exception|traceback|panic|fatal|denied|refused|timed?[ _-]?out|assert(ion)?|segfault|npe|undefined reference|cannot find|not found|warning)(?![A-Za-z0-9]))/i;
const ansi = /\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g;
const noise = /^\s*(?:[✓✔√]\s|PASS\s|ok \d+\b|\[PASS\])|\sPASSED\b|^\s*(?:Downloading|Downloaded|Fetching|Resolving|Receiving objects|Compiling|Installing|Extracting|Unpacking|Progress)\b/;

export type CompressOptions = {
	readonly maxChars?: number;
	readonly headLines?: number;
	readonly tailLines?: number;
	readonly scrub?: boolean;
};

export function toolAllowed(name: string): boolean {
	const lower = name.toLowerCase();
	return !neverCompress.has(lower) && allowed.has(lower);
}

/** Returns the original string unless compression produces a meaningful win. Never throws. */
export function compressText(text: string, toolName: string, options: CompressOptions = {}): string {
	try {
		if (!toolAllowed(toolName) || text.length <= SCRUB_MIN) return text;
		const maxChars = positive(options.maxChars, DEFAULT_MAX_CHARS);
		const headLines = positive(options.headLines, DEFAULT_HEAD_LINES);
		const tailLines = positive(options.tailLines, DEFAULT_TAIL_LINES);
		let updated = options.scrub === false ? text : scrub(text);
		if (updated.length > maxChars && updated.split("\n").length > headLines + tailLines) {
			const elided = elide(updated, maxChars, headLines, tailLines);
			if (elided !== undefined) updated = elided;
		}
		return text.length - updated.length >= MIN_WIN ? updated : text;
	} catch {
		return text;
	}
}

function positive(value: number | undefined, fallback: number): number {
	return value !== undefined && Number.isFinite(value) && value > 0 ? Math.floor(value) : fallback;
}

function scrub(text: string): string {
	let value = minifyJson(text.replace(ansi, ""));
	value = value.replace(/[ \t]+$/gm, "").replace(/\n{3,}/g, "\n\n");
	const lines = value.split("\n");
	const collapsed: string[] = [];
	for (let i = 0; i < lines.length;) {
		let j = i;
		while (j < lines.length && lines[j] === lines[i]) j++;
		const count = j - i;
		if (count >= 4 && lines[i].trim()) collapsed.push(lines[i], `... [chisle: line repeated ${count}×] ...`);
		else for (let k = 0; k < count; k++) collapsed.push(lines[i]);
		i = j;
	}
	const kept: string[] = [];
	for (let i = 0; i < collapsed.length;) {
		let j = i;
		while (j < collapsed.length && noise.test(collapsed[j]) && !salvagePattern.test(collapsed[j])) j++;
		if (j - i >= 6) kept.push(collapsed[i], collapsed[i + 1], `... [chisle: ${j - i - 3} more passing/progress lines like these] ...`, collapsed[j - 1]);
		else {
			j = Math.max(j, i + 1);
			for (let k = i; k < j; k++) kept.push(collapsed[k]);
		}
		i = j;
	}
	return kept.join("\n");
}

/** Text-level JSON minification avoids changing large integer IDs. */
function minifyJson(text: string): string {
	const value = text.trim();
	if (!/^[[{]/.test(value) || !/\n\s/.test(value)) return text;
	try { JSON.parse(value); } catch { return text; }
	let out = "";
	let inString = false;
	for (let i = 0; i < value.length; i++) {
		const char = value[i];
		if (inString) {
			out += char;
			if (char === "\\") out += value[++i];
			else if (char === '"') inString = false;
		} else if (char === '"') { inString = true; out += char; }
		else if (char !== " " && char !== "\n" && char !== "\r" && char !== "\t") out += char;
	}
	return out;
}

function elide(text: string, maxChars: number, headLines: number, tailLines: number): string | undefined {
	const lines = text.split("\n");
	const head = lines.slice(0, headLines);
	const tail = lines.slice(-tailLines);
	const middle = lines.slice(headLines, lines.length - tailLines);
	const salvaged: string[] = [];
	for (const line of middle) {
		if (salvaged.length >= MAX_SALVAGED) break;
		const candidate = salvageLine(line);
		if (candidate !== undefined) salvaged.push(candidate);
	}
	const marker = `... [chisle: elided ${middle.length} lines, kept first ${headLines}, last ${tailLines}${salvaged.length ? `, and ${salvaged.length} error-like line(s) below` : ""}. Raw output remains recoverable from transcript history.] ...`;
	const output = head.concat([marker], salvaged, tail).join("\n");
	return output.length < text.length && output.length <= maxChars ? output : undefined;
}

function salvageLine(line: string): string | undefined {
	const match = salvagePattern.exec(line.replace(/error-like/gi, "diagnostic"));
	if (match === null) return undefined;
	if (line.length <= MAX_SALVAGE_LINE) return line;
	const limit = MAX_SALVAGE_LINE - 2;
	const start = Math.max(0, Math.min(match.index - Math.floor((limit - match[0].length) / 2), line.length - limit));
	const end = start + limit;
	return `${start > 0 ? "…" : ""}${safeSlice(line, start, end)}${end < line.length ? "…" : ""}`;
}

function safeSlice(text: string, start: number, end: number): string {
	let from = Math.max(0, Math.min(text.length, start));
	let to = Math.max(from, Math.min(text.length, end));
	if (splitsSurrogatePair(text, from)) from++;
	if (splitsSurrogatePair(text, to)) to--;
	return text.slice(from, Math.max(from, to));
}

function splitsSurrogatePair(text: string, index: number): boolean {
	if (index <= 0 || index >= text.length) return false;
	const before = text.charCodeAt(index - 1);
	const after = text.charCodeAt(index);
	return before >= 0xd800 && before <= 0xdbff && after >= 0xdc00 && after <= 0xdfff;
}
