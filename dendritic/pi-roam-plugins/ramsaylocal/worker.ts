import { defineFacet, type Provider } from "@earendil-works/pi-roam/v1";
import { openAICompletionsApi } from "@earendil-works/pi-roam/v1/worker";
import { thingHarness } from "@earendil-works/pi-roam/v1/worker/harness";
import { ModelProviderCode } from "@earendil-works/pi-roam/v1/worker/providers";
import { RAMSAY_PROVIDER, RamsayLocalProvider } from "./contract.ts";

export default defineFacet((_host, self) => {
	thingHarness(self, RamsayLocalProvider);
	self.contribute(ModelProviderCode, [{ kind: RamsayLocalProvider.name, load: async () => localProvider() }]);
});

function localProvider(): Provider {
	const streams = openAICompletionsApi();
	return {
		id: RAMSAY_PROVIDER,
		name: "Ramsay local",
		auth: { apiKey: { name: "API key", resolve: async () => undefined } },
		chatApis: ["openai-completions"],
		getModels: () => [],
		stream: (model, context, options) => streams.stream(model, context, options),
		streamSimple: (model, context, options) => streams.streamSimple(model, context, options),
	};
}
