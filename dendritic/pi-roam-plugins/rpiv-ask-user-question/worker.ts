import { arr, defineFacet, obj, opt, PersonId, str, SessionRequestReceipt } from "@earendil-works/pi-roam/v1";
import { defineExtension, defineTool, raiseAsAgents } from "@earendil-works/pi-roam/v1/worker";
import { HarnessPlugins } from "@earendil-works/pi-roam/v1/worker/harness";
import { Questionnaire, QuestionnaireQuestions } from "./contract.ts";
import { rpivAskUserQuestionPlugin } from "./plugin.ts";

const extension = defineExtension({
	name: rpivAskUserQuestionPlugin.id("agent"),
	tools: [
		defineTool({
			name: "ask_user_question",
			description: "Ask up to four structured questions with options or custom answers. Returns a receipt immediately; answers arrive separately. Group clarifying questions into one call.",
			parameters: obj({
				questions: QuestionnaireQuestions,
				why: opt(str({ max: 4000 })),
				to: opt(arr(PersonId)),
			}),
			structuredOutputSchema: SessionRequestReceipt,
			execute: async ({ questions, why, to }, _api, context) => {
				const receipt = await raiseAsAgents(Questionnaire, {
					input: { questions },
					why: why ?? "",
					...(to === undefined ? {} : { to }),
				}, context);
				return { output: [{ type: "text" as const, text: `Questionnaire ${receipt.request} is open.` }], structuredOutput: receipt };
			},
		}),
	],
});

export default defineFacet((_host, self) => {
	self.contribute(HarnessPlugins, [extension]);
});
