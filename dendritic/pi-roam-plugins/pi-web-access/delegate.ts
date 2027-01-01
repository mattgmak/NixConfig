export type NestedResultLike = {
	readonly structuredOutput?: unknown;
	readonly diagnostics?: readonly { readonly message: string }[];
};

/** Converts a nested MCP result without assuming a structured-output schema. */
export function nestedResultText(result: NestedResultLike): string {
	if (typeof result.structuredOutput === "string") return result.structuredOutput;
	if (result.structuredOutput !== undefined) {
		try {
			return JSON.stringify(result.structuredOutput);
		} catch {
			return String(result.structuredOutput);
		}
	}
	const diagnostic = result.diagnostics?.map((entry) => entry.message).filter(Boolean).join("\n");
	return diagnostic ?? "The web access tool returned no content.";
}
