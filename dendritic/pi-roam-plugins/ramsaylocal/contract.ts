import { type ModelId, ModelProvider, type ProviderTypeId } from "@earendil-works/pi-roam/v1/providers";
import { ramsayLocalPlugin } from "./plugin.ts";

/** Ramsay's local NemoChonk model, made once in Pi when this plugin is installed. */
export const RamsayLocalProvider = ramsayLocalPlugin.thing("provider", {
	implements: ModelProvider,
	version: 2,
	seed: { name: "Ramsay local", input: {} },
	ticks: {},
});

export const RAMSAY_PROVIDER = "ramsay-local" as ProviderTypeId;
export const NEMOCHONK_MODEL = {
	id: "nemochonk/nemochonk" as ModelId,
	name: "NemoChonk",
	api: "openai-completions",
	provider: RAMSAY_PROVIDER,
	baseUrl: "http://127.0.0.1:9292/v1",
	reasoning: true,
	input: ["text" as const, "image" as const],
	cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
	contextWindow: 262_144,
	maxTokens: 16_384,
};
