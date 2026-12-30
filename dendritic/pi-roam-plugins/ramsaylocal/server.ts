import { constant, defineFacet, invalid } from "@earendil-works/pi-roam/v1";
import { DEFAULT_PROMPT_CACHE, type ModelsRefreshedAt, PromptCache } from "@earendil-works/pi-roam/v1/providers";
import { thingServer } from "@earendil-works/pi-roam/v1/server";
import {
	ModelDefinitions,
	ModelRows,
	modelInfo,
	modelRows,
	setPromptCache,
} from "@earendil-works/pi-roam/v1/server/providers";
import { NEMOCHONK_MODEL, RAMSAY_PROVIDER, RamsayLocalProvider } from "./contract.ts";
import { ramsayLocalPlugin } from "./plugin.ts";

const PromptCacheValue = ramsayLocalPlugin.thingValue(RamsayLocalProvider, "prompt-cache", {
	version: 1,
	schema: PromptCache,
	empty: DEFAULT_PROMPT_CACHE,
});
const RamsayModelRows = ramsayLocalPlugin.local("model-rows", {
	version: 1,
	params: {},
	members: { rows: ModelRows },
});
const INFOS = [modelInfo(NEMOCHONK_MODEL)];

export default defineFacet((host, self) => {
	host.serve(RamsayModelRows, (_params, object) => ({ rows: modelRows(object, constant(INFOS)) }));
	thingServer(host, RamsayLocalProvider, {
		values: [PromptCacheValue],
		implement: ({ thing, self: object }) => {
			const promptCache = PromptCacheValue.at(object, thing);
			return {
				info: constant({
					providerType: RAMSAY_PROVIDER,
					providerName: "Ramsay local",
					method: "api_key" as const,
					status: "signedIn" as const,
					catalog: { kind: "listed" as const },
				}),
				models: object.list("models", object.get(RamsayModelRows, {}).rows).value,
				authorize: async () => ({
					auth: {
						apiKey: "none",
						headers: { "X-Kiln-Client": "pi-roam" },
					},
				}),
				signInAgain: async () => {
					throw invalid("args", "matt.ramsaylocal: no sign-in; the local endpoint is keyless");
				},
				modelsRefreshedAt: constant<ModelsRefreshedAt>({ kind: "none" }),
				refreshModels: async () => {
					throw invalid("args", "matt.ramsaylocal: the model definition is fixed");
				},
				promptCache: promptCache.value,
				setPromptCache: (change, ctx) => setPromptCache(promptCache, change, ctx),
			};
		},
	});
	self.contribute(ModelDefinitions, [
		{
			kind: RamsayLocalProvider.name,
			definition: async (_thing, model) => (model === NEMOCHONK_MODEL.id ? NEMOCHONK_MODEL : undefined),
		},
	]);
});
