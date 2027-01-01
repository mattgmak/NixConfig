import { defineFacet } from "@earendil-works/pi-roam/v1";
import {
	CompactionTask,
	defineExtension,
	hook,
} from "@earendil-works/pi-roam/v1/worker";
import { HarnessPlugins } from "@earendil-works/pi-roam/v1/worker/harness";
import { transparentCompactPlugin } from "./plugin.ts";
import { transparentCheckpoint } from "./summary.ts";
import { contextListTool, contextSearchTool, contextShowTool } from "./tools.ts";

const extension = defineExtension({
	name: transparentCompactPlugin.id("agent"),
	tools: [contextListTool(), contextSearchTool(), contextShowTool()],
	hooks: [
		hook(CompactionTask, {
			beforeCompact: (compaction) => ({
				kind: "summary" as const,
				summary: transparentCheckpoint(compaction),
			}),
		}),
	],
});

export default defineFacet((_host, self) => {
	self.contribute(HarnessPlugins, [extension]);
});
