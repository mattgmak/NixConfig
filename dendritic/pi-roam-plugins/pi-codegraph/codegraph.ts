import { spawn } from "node:child_process";
import { stat } from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";

export const MAX_DIAGNOSTIC_LENGTH = 1000;
export const SESSION_TIMEOUT_MS = 20_000;
export const EMPTY_FILES_MARKER = "No files found matching the criteria.";

export type CodeGraphToolName =
	| "codegraph_search"
	| "codegraph_callers"
	| "codegraph_callees"
	| "codegraph_impact"
	| "codegraph_explore"
	| "codegraph_node"
	| "codegraph_status"
	| "codegraph_files";
export type CodeGraphParams = Record<string, unknown> & { projectPath?: string };
type JsonRpcRequest = (method: string, params: Record<string, unknown>) => Promise<unknown>;

export async function resolveProjectCwd(projectPath: string | undefined, fallback: string | undefined): Promise<string> {
	const cwd = projectPath?.trim() || fallback;
	if (cwd === undefined || !path.isAbsolute(cwd)) throw new Error("CodeGraph projectPath must be an absolute path.");
	let info;
	try {
		info = await stat(cwd);
	} catch {
		throw new Error("CodeGraph projectPath does not exist or is not accessible.");
	}
	if (!info.isDirectory()) throw new Error("CodeGraph projectPath must point to a directory.");
	return cwd;
}

export function normalizeFilesPath(inputPath: string | undefined, projectCwd: string): string | undefined {
	if (inputPath === undefined || inputPath.trim() === "") return undefined;
	const trimmed = inputPath.trim();
	let expanded = trimmed;
	if (expanded === "~" || expanded.startsWith("~/")) expanded = path.join(process.env.HOME ?? "", expanded.slice(1));
	if (path.isAbsolute(expanded)) {
		const relative = path.relative(projectCwd, expanded);
		if (relative === "") return undefined;
		if (!relative.startsWith("..") && !path.isAbsolute(relative)) return relative.split(path.sep).join("/");
	}
	return trimmed.split(path.sep).join("/");
}

export function annotateFilesResult(resultText: string, originalPath?: string): string {
	if (originalPath === undefined || !resultText.includes(EMPTY_FILES_MARKER)) return resultText;
	return `${resultText}\n\nHint: codegraph_files interprets \"path\" as a root-relative POSIX prefix (e.g. \"src/components\"). The filter \"${originalPath}\" did not match any indexed path.`;
}

export function sanitizeDiagnostic(value: string): string {
	const redacted = value
		.replace(/\u001b\[[0-9;]*m/g, "")
		.replace(/\b([A-Z0-9_]*(?:TOKEN|SECRET|PASSWORD|API_KEY|APIKEY|AUTH)[A-Z0-9_]*=)\S+/gi, "$1[redacted]")
		.replace(/\bBearer\s+[A-Za-z0-9._~+/=-]+/gi, "Bearer [redacted]")
		.replace(/--(?:token|secret|password|api-key|apikey|otp)(?:=|\s+)\S+/gi, "--[redacted]");
	return redacted.length > MAX_DIAGNOSTIC_LENGTH ? `${redacted.slice(0, MAX_DIAGNOSTIC_LENGTH)}...` : redacted;
}

/** Calls one tool in a short-lived CodeGraph MCP stdio session. */
export async function callCodeGraphTool(
	name: CodeGraphToolName,
	params: CodeGraphParams,
	fallbackCwd: string | undefined,
	signal?: AbortSignal,
): Promise<string> {
	const projectCwd = await resolveProjectCwd(params.projectPath, fallbackCwd);
	const originalFilesPath = name === "codegraph_files" && typeof params.path === "string" ? params.path : undefined;
	const args = { ...params };
	if (name === "codegraph_files") {
		const normalized = normalizeFilesPath(params.path as string | undefined, projectCwd);
		if (normalized === undefined) delete args.path;
		else args.path = normalized;
	}
	const result = await withCodeGraphSession(projectCwd, signal, (request) => request("tools/call", { name, arguments: args }));
	const text = resultText(result);
	if (isErrorResult(result)) throw new Error(text || "CodeGraph tool failed.");
	const finalText = text || JSON.stringify(result);
	return name === "codegraph_files" ? annotateFilesResult(finalText, originalFilesPath) : finalText;
}

async function withCodeGraphSession<T>(
	cwd: string,
	signal: AbortSignal | undefined,
	fn: (request: JsonRpcRequest) => Promise<T>,
): Promise<T> {
	const child = spawn(process.env.CODEGRAPH_BIN ?? process.env.CODEGraph_BIN ?? "codegraph", ["serve", "--mcp", "--path", cwd], {
		cwd,
		env: process.env,
		stdio: ["pipe", "pipe", "pipe"],
	});
	const pending = new Map<number, { resolve(value: unknown): void; reject(error: Error): void }>();
	let nextId = 1;
	let stderr = "";
	let stdout = "";
	let timer: ReturnType<typeof setTimeout> | undefined;
	const rejectAll = (error: Error) => {
		for (const entry of pending.values()) entry.reject(error);
		pending.clear();
	};
	const cleanup = () => {
		if (timer !== undefined) clearTimeout(timer);
		signal?.removeEventListener("abort", onAbort);
		rejectAll(new Error("CodeGraph MCP process closed before responding."));
		if (!child.killed) child.kill();
	};
	const onAbort = () => cleanup();
	signal?.addEventListener("abort", onAbort, { once: true });
	child.stdout.on("data", (chunk: Buffer) => {
		stdout += chunk.toString("utf8");
		let newline = stdout.indexOf("\n");
		while (newline !== -1) {
			const line = stdout.slice(0, newline).trim();
			stdout = stdout.slice(newline + 1);
			if (line !== "") resolveLine(line, pending);
			newline = stdout.indexOf("\n");
		}
	});
	child.stderr.on("data", (chunk: Buffer) => {
		stderr = (stderr + chunk.toString("utf8")).slice(-8000);
	});
	child.on("error", (error) => rejectAll(error));
	child.on("exit", (code) => {
		if (pending.size === 0) return;
		const diagnostic = sanitizeDiagnostic(stderr.trim());
		rejectAll(new Error(diagnostic || `CodeGraph MCP process exited with code ${code}`));
	});
	const request: JsonRpcRequest = (method, params) => new Promise((resolve, reject) => {
		const id = nextId++;
		pending.set(id, { resolve, reject });
		child.stdin.write(`${JSON.stringify({ jsonrpc: "2.0", id, method, params })}\n`);
	});
	const timeout = new Promise<never>((_, reject) => {
		timer = setTimeout(() => {
			if (!child.killed) child.kill();
			reject(new Error(`CodeGraph MCP session timed out after ${SESSION_TIMEOUT_MS}ms. Try running \"codegraph unlock\" in the project directory, then restart pi.`));
		}, SESSION_TIMEOUT_MS);
	});
	try {
		const rootUri = pathToFileURL(cwd).href;
		await request("initialize", {
			protocolVersion: "2024-11-05",
			rootUri,
			workspaceFolders: [{ uri: rootUri, name: path.basename(cwd) || cwd }],
			capabilities: {},
			clientInfo: { name: "pi-codegraph", version: "0.1.0" },
		});
		child.stdin.write(`${JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized", params: {} })}\n`);
		return await Promise.race([fn(request), timeout]);
	} finally {
		cleanup();
	}
}

function resolveLine(line: string, pending: Map<number, { resolve(value: unknown): void; reject(error: Error): void }>): void {
	let message: { id?: number; result?: unknown; error?: { message?: string } };
	try {
		message = JSON.parse(line) as typeof message;
	} catch {
		return;
	}
	if (message.id === undefined) return;
	const entry = pending.get(message.id);
	if (entry === undefined) return;
	pending.delete(message.id);
	if (message.error !== undefined) entry.reject(new Error(message.error.message ?? JSON.stringify(message.error)));
	else entry.resolve(message.result);
}

function isErrorResult(result: unknown): boolean {
	return result !== null && typeof result === "object" && (result as { isError?: unknown }).isError === true;
}

function resultText(result: unknown): string {
	if (result === null || typeof result !== "object") return "";
	const content = (result as { content?: unknown }).content;
	if (!Array.isArray(content)) return "";
	return content.flatMap((part) => {
		if (part === null || typeof part !== "object" || (part as { type?: unknown }).type !== "text") return [];
		const text = (part as { text?: unknown }).text;
		return typeof text === "string" ? [text] : [];
	}).join("\n");
}
