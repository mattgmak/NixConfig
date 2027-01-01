import { arr, bool, defineFacet, int, lit, obj, opt, str, union } from "@earendil-works/pi-roam/v1";
import { defineExtension, defineTool } from "@earendil-works/pi-roam/v1/worker";
import { HarnessPlugins } from "@earendil-works/pi-roam/v1/worker/harness";
import { nestedResultText } from "./delegate.ts";
import { piWebAccessPlugin } from "./plugin.ts";

const provider = opt(union([str(), arr(str(), { min: 1 })]));
const recency = opt(union([lit("day"), lit("week"), lit("month"), lit("year")]));
const domains = opt(arr(str()));
const proxy = opt(str());
const numResults = opt(int({ min: 1, max: 20 }));

function register(name: "web_search" | "fetch_content" | "get_search_content" | "source_check", description: string, parameters: Record<string, any>) {
	return defineTool({
		name,
		description,
		parameters: obj(parameters),
		execute: async (args, api, context) => {
			const namespace = process.env.PI_WEB_ACCESS_MCP_NAMESPACE ?? "mcp__web_access";
			const result = await api.executeTool(`${namespace}__${name}`, args as Record<string, any>, context, { wait: true });
			const text = nestedResultText(result);
			return { output: [{ type: "text" as const, text }], ...(result.isError ? { isError: true as const } : {}) };
		},
	});
}

const extension = defineExtension({
	name: piWebAccessPlugin.id("agent"),
	tools: [
		register("web_search", "Search the web through the configured web_access MCP server.", {
			query: opt(str()), queries: opt(arr(str())), numResults, includeContent: opt(bool()), recencyFilter: recency,
			domainFilter: domains, category: opt(str()), provider, proxy,
		}),
		register("fetch_content", "Fetch URLs, GitHub repositories, or PDFs through web_access.", {
			url: opt(str()), urls: opt(arr(str())), mode: opt(union([lit("readable"), lit("raw")])),
			forceClone: opt(bool()), proxy,
		}),
		register("get_search_content", "Retrieve or find passages in stored web_access results.", {
			responseId: str(), query: opt(str()), queryIndex: opt(int({ min: 0 })), url: opt(str()), urlIndex: opt(int({ min: 0 })),
			offset: opt(int({ min: 0 })), limit: opt(int({ min: 1 })),
			findText: opt(union([str({ min: 1, max: 500 }), arr(str({ min: 1, max: 500 }), { min: 1, max: 10 })])),
			findMode: opt(union([lit("exact"), lit("case-insensitive"), lit("fuzzy")])),
		}),
		register("source_check", "Gather cited web sources for a claim through web_access.", {
			claim: str(), queries: opt(arr(str())), numResults, fetchContent: opt(bool()), recencyFilter: recency,
			domainFilter: domains, provider, proxy,
		}),
	],
});

export default defineFacet((_host, self) => {
	self.contribute(HarnessPlugins, [extension]);
});
