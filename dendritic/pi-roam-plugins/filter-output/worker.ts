import { defineFacet } from "@earendil-works/pi-roam/v1";
import { defineExtension } from "@earendil-works/pi-roam/v1/worker";
import { HarnessPlugins } from "@earendil-works/pi-roam/v1/worker/harness";
import { filterOutputPlugin } from "./plugin.ts";

// The ordered policy lives in agent-ste; this facet keeps the redaction library installable.
export default defineFacet((_host, self) => {
	self.contribute(HarnessPlugins, [defineExtension({ name: filterOutputPlugin.id("library") })]);
});
