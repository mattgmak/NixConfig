import { arr, described, int, obj, str } from "@earendil-works/pi-roam/v1";
import { defineFacet } from "@earendil-works/pi-roam/v1";
import {
	GenerationTask,
	ToolTask,
	defineExtension,
	hook,
} from "@earendil-works/pi-roam/v1/worker";
import { HarnessPlugins, defineTool } from "@earendil-works/pi-roam/v1/worker/harness";
import { agentStePlugin } from "./plugin.ts";
import { policyMessages } from "./policy.ts";
import { check, commitSubject, editSubject, fileSubject, format, lint, newEngine, type Subject } from "./ste.ts";

const engine = newEngine();

function baseName(name: string): string {
	const parts = name.toLowerCase().split("__");
	return parts[parts.length - 1] ?? name.toLowerCase();
}

function record(value: unknown): Record<string, unknown> | undefined {
	return value !== null && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : undefined;
}

function string(value: unknown): string | undefined {
	return typeof value === "string" ? value : undefined;
}

function subjectFor(name: string, args: Record<string, unknown>): Subject | undefined {
	switch (baseName(name)) {
		case "write": {
			const path = string(args.path) ?? string(args.file_path) ?? "";
			const content = string(args.content) ?? "";
			return fileSubject(path, content);
		}
		case "edit": {
			const path = string(args.path) ?? string(args.file_path) ?? "";
			const edits = Array.isArray(args.edits) ? args.edits : [args];
			const texts = edits.map((edit) => {
				const value = record(edit);
				return string(value?.newText) ?? string(value?.new_string) ?? "";
			});
			return editSubject(path, texts);
		}
		case "bash":
			return commitSubject(string(args.command) ?? "");
		default:
			return undefined;
	}
}

const extension = defineExtension({
	name: agentStePlugin.id("agent"),
	tools: [
		defineTool({
			name: "ste_lint",
			description: "Checks text against the compiled Simplified Technical English rules without changing it.",
			parameters: obj({ text: described(str({ min: 1 }), "Prose to lint.") }),
			structuredOutputSchema: obj({
				text: described(str(), "Human-readable lint report."),
				violations: described(arr(obj({
					ruleId: str(), severity: str(), line: int(), column: int(), message: str(),
				})), "Violations in source order."),
			}),
			replay: "safe",
			execute: async ({ text }) => {
				const violations = lint(engine, text);
				const report = violations.length === 0 ? "No violation." : `${violations.length} violation(s):\n${format(violations)}`;
				return { output: [{ type: "text" as const, text: report }], structuredOutput: { text: report, violations } };
			},
		}),
	],
	hooks: [
		hook(GenerationTask, {
			beforeRequest: (request) => {
				try {
					return { messages: policyMessages(request.messages) };
				} catch {
					// A policy fault must not prevent the model request.
					return { messages: request.messages };
				}
			},
		}),
		hook(ToolTask, {
			beforeTool: (call) => {
				try {
					const subject = subjectFor(call.name, call.arguments);
					if (subject === undefined) return undefined;
					const result = check(engine, subject);
					return result.reason === undefined ? undefined : { block: result.reason };
				} catch {
					// STE is a gate, not a reason to stop the tool pipeline on its own fault.
					return undefined;
				}
			},
		}),
	],
});

export default defineFacet((_host, self) => {
	self.contribute(HarnessPlugins, [extension]);
});
