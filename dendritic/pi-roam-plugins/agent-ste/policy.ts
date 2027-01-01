import type { Message } from "@earendil-works/pi-roam/v1/worker";
import { compressText } from "./compress.ts";
import { redactText, sensitiveFile } from "./redact.ts";

/**
 * Transform only the request copy. Durable stores the original tool result;
 * redaction and compression therefore run in this exact order on every request.
 */
export function policyMessages(messages: readonly Message[]): readonly Message[] {
	const calls = new Map<string, { name: string; arguments: unknown }>();
	for (const message of messages) {
		if (message.role !== "assistant") continue;
		for (const block of message.content) {
			if (block.type === "toolCall") calls.set(block.id, { name: block.name, arguments: block.arguments });
		}
	}
	let changed = false;
	const result = messages.map((message) => {
		if (message.role !== "toolResult") return message;
		const call = calls.get(message.toolCallId);
		const name = baseName(call?.name ?? message.toolName);
		const path = readPath(call?.arguments);
		let content = message.content;
		if (name === "read" && path !== undefined && sensitiveFile(path)) {
			content = [{ type: "text", text: `[Contents of ${path} redacted for security]` }];
		} else {
			content = content.map((block) => {
				if (block.type !== "text") return block;
				const redacted = redactText(block.text);
				const compressed = compressText(redacted, name);
				return compressed === block.text ? block : { ...block, text: compressed };
			});
		}
		if (content === message.content || content.every((block, index) => block === message.content[index])) return message;
		changed = true;
		return { ...message, content };
	});
	return changed ? result : messages;
}

function baseName(name: string): string {
	const parts = name.toLowerCase().split("__");
	return parts[parts.length - 1] ?? name.toLowerCase();
}

function readPath(argumentsValue: unknown): string | undefined {
	if (argumentsValue === null || typeof argumentsValue !== "object" || Array.isArray(argumentsValue)) return undefined;
	const record = argumentsValue as Record<string, unknown>;
	const path = record.path ?? record.filePath ?? record.file_path;
	return typeof path === "string" ? path : undefined;
}
