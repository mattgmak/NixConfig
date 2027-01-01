// @ts-expect-error The runtime is staged from the agent-ste submodule's ignored dist directory.
import * as engine from "./runtime/ste/ste.mjs";
// @ts-expect-error The runtime is staged from the agent-ste submodule's ignored dist directory.
import * as selection from "./runtime/ste/ste/select.mjs";

export type Severity = "hard" | "soft" | "off";
export type Violation = { readonly ruleId: string; readonly severity: Severity; readonly line: number; readonly column: number; readonly message: string };
export type Subject = { readonly text: string; readonly label: string };
type Handle = { readonly compiled: unknown; readonly rules: Readonly<Record<string, Severity>> };
type Runtime = {
	new_engine(): { isOk(): boolean; 0: unknown };
	lint_json_with(compiled: unknown, text: string): string;
	rule_names_json(): string;
	prompt_text(): string;
};
type Selection = { lintable_text(path: string, content: string): string };
const runtime = engine as unknown as Runtime;
const select = selection as unknown as Selection;

export function newEngine(rules: Readonly<Record<string, Severity>> = {}): Handle {
	const result = runtime.new_engine();
	if (!result.isOk()) throw new Error("ste: the rule engine failed to compile its patterns");
	return { compiled: result[0], rules };
}

export function lint(handle: Handle, text: string): Violation[] {
	const found = JSON.parse(runtime.lint_json_with(handle.compiled, text)) as Violation[];
	return found.flatMap((violation) => {
		const setting = handle.rules[violation.ruleId];
		if (setting === undefined) return [violation];
		return setting === "off" ? [] : [{ ...violation, severity: setting }];
	});
}

export function check(handle: Handle, subject: Subject): { violations: Violation[]; hard: Violation[]; soft: Violation[]; reason?: string } {
	const violations = lint(handle, subject.text);
	const hard = violations.filter((violation) => violation.severity === "hard");
	const soft = violations.filter((violation) => violation.severity === "soft");
	return { violations, hard, soft, ...(hard.length === 0 ? {} : { reason: blockReason(subject.label, hard) }) };
}

export function fileSubject(path: string, content: string): Subject | undefined {
	const text = select.lintable_text(path, content);
	return text === "" ? undefined : { text, label: path };
}

export function editSubject(path: string, texts: readonly string[]): Subject | undefined {
	return fileSubject(path, texts.join("\n"));
}

export function replySubject(text: string): Subject | undefined {
	return text.trim() === "" ? undefined : { text, label: "the reply" };
}

export function commitSubject(command: string): Subject | undefined {
	const message = bashMessage(command);
	return message === undefined ? undefined : { text: message, label: /git\s+(?:[^\s;|&]+\s+)*?commit\b/.test(command) ? "the commit message" : "the message" };
}

export function format(violations: readonly Violation[]): string {
	return violations.map((violation) => `  ${violation.line}:${violation.column}  ${violation.message}  [${violation.ruleId}]`).join("\n");
}

export function blockReason(label: string, hard: readonly Violation[], tail = "Rewrite the text and call the tool again."): string {
	return `Simplified Technical English: ${hard.length} violation(s) in ${label}.\n${format(hard)}\n${tail}`;
}

export function promptText(handle: Handle): string {
	const text = runtime.prompt_text();
	const off = Object.entries(handle.rules).filter(([, setting]) => setting === "off").map(([name]) => `(${name})`);
	return off.length === 0 ? text : text.split("\n").filter((line) => !off.some((mark) => line.endsWith(mark))).join("\n");
}

export function ruleNames(): string[] {
	return JSON.parse(runtime.rule_names_json()) as string[];
}

/** Extracts prose flags without treating file modes or shell variables as messages. */
export function bashMessage(command: string): string | undefined {
	const found: string[] = [];
	const patterns = [
		/(?:^|\s)-[a-zA-Z]*m[ \t]*(?:(['"])([\s\S]*?)\1|([^\s'"][^\s]*))/g,
		/--message(?:=|[ \t]+)(?:(['"])([\s\S]*?)\1|([^\s'"][^\s]*))/g,
	];
	for (const pattern of patterns) {
		pattern.lastIndex = 0;
		let match = pattern.exec(command);
		while (match !== null) {
			const value = match[2] ?? match[3];
			if (value !== undefined && readsAsProse(value)) found.push(value);
			match = pattern.exec(command);
		}
	}
	const heredoc = command.match(/-F\s*-[^\n]*\n<<['"]?(\w+)['"]?\n([\s\S]*?)\n\1/);
	if (heredoc !== null) found.push(heredoc[2]);
	const text = found.join("\n\n");
	return text.trim() === "" ? undefined : text;
}

function readsAsProse(value: string): boolean {
	const words = value.trim().split(/\s+/).filter((word) => /[a-zA-Z]/.test(word));
	return words.length >= 2 && /[a-z]/.test(value);
}
