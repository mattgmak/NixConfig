import {
	bool,
	defineFacet,
	described,
	int,
	lit,
	obj,
	opt,
	str,
	union,
} from "@earendil-works/pi-roam/v1";
import { defineExtension, defineTool } from "@earendil-works/pi-roam/v1/worker";
import { HarnessPlugins } from "@earendil-works/pi-roam/v1/worker/harness";
import { callCodeGraphTool, type CodeGraphParams, type CodeGraphToolName } from "./codegraph.ts";
import { piCodegraphPlugin } from "./plugin.ts";

const projectPath = opt(described(str(), "Absolute path to an initialized CodeGraph project; defaults to the session cwd."));
const limit = opt(int({ min: 1, max: 100 }));
const depth = opt(int({ min: 1, max: 10 }));
const kind = opt(union([
	lit("function"), lit("method"), lit("class"), lit("interface"), lit("type"), lit("variable"), lit("route"), lit("component"),
]));

function register(name: CodeGraphToolName, description: string, parameters: Record<string, any>) {
	return defineTool({
		name,
		description,
		parameters: obj(parameters),
		structuredOutputSchema: obj({ text: str() }),
		execute: async (args, api, context) => {
			const text = await callCodeGraphTool(name, args as CodeGraphParams, api.env?.cwd, context.abortSignal);
			return { output: [{ type: "text" as const, text }], structuredOutput: { text } };
		},
	});
}

const extension = defineExtension({
	name: piCodegraphPlugin.id("agent"),
	tools: [
		register("codegraph_search", "Quick symbol search by name. Returns locations only.", { query: str(), kind, limit, projectPath }),
		register("codegraph_callers", "Find functions or methods that call a specific symbol.", { symbol: str(), limit, projectPath }),
		register("codegraph_callees", "Find functions or methods that a specific symbol calls.", { symbol: str(), limit, projectPath }),
		register("codegraph_impact", "Analyze the impact radius of changing a symbol.", { symbol: str(), depth, projectPath }),
		register("codegraph_explore", "Return source for related symbols grouped by file.", { query: str(), maxFiles: opt(int({ min: 1, max: 50 })), projectPath }),
		register("codegraph_node", "Get one symbol's details plus callers and callees.", { symbol: str(), includeCode: opt(bool()), projectPath }),
		register("codegraph_status", "Get the local CodeGraph index status.", { projectPath }),
		register("codegraph_files", "Get project file structure from the CodeGraph index.", {
			path: opt(str()),
			pattern: opt(str()),
			format: opt(union([lit("tree"), lit("flat"), lit("grouped")])),
			includeMetadata: opt(bool()),
			maxDepth: opt(int({ min: 0 })),
			projectPath,
		}),
	],
});

export default defineFacet((_host, self) => {
	self.contribute(HarnessPlugins, [extension]);
});
