import { arr, bool, int, invalid, obj, opt, participant, str, type Static } from "@earendil-works/pi-roam/v1";
import { rpivAskUserQuestionPlugin } from "./plugin.ts";

export const QuestionnaireOption = obj({
	label: str({ min: 1, max: 100 }),
	description: str({ max: 1000 }),
	preview: opt(str({ max: 10_000 })),
});
export const QuestionnaireQuestions = arr(obj({
	question: str({ min: 1, max: 4000 }),
	header: opt(str({ max: 200 })),
	options: arr(QuestionnaireOption, { min: 2, max: 6 }),
	multiSelect: opt(bool()),
}), { min: 1, max: 4 });
export const QuestionnaireInput = obj({ questions: QuestionnaireQuestions });
export const QuestionnaireAnswerItem = obj({
	questionIndex: int({ min: 0 }),
	optionIndexes: arr(int({ min: 0 })),
	text: opt(str({ max: 4000 })),
});
export const QuestionnaireAnswer = obj({
	answers: arr(QuestionnaireAnswerItem, { min: 1, max: 4 }),
	note: opt(str({ max: 4000 })),
});
export type QuestionnaireInputValue = Static<typeof QuestionnaireInput>;
export type QuestionnaireAnswerValue = Static<typeof QuestionnaireAnswer>;

export function blankQuestionnaireAnswer(input: QuestionnaireInputValue): QuestionnaireAnswerValue {
	return { answers: input.questions.map((_, questionIndex) => ({ questionIndex, optionIndexes: [], text: "" })) };
}

export function validateQuestionnaireAnswer(input: QuestionnaireInputValue, answer: QuestionnaireAnswerValue): void {
	if (answer.answers.length !== input.questions.length) throw invalid("args", "Answer every question exactly once.");
	const seen = new Set<number>();
	for (const item of answer.answers) {
		if (seen.has(item.questionIndex)) throw invalid("args", "A question was answered more than once.");
		seen.add(item.questionIndex);
		const question = input.questions[item.questionIndex];
		if (question === undefined) throw invalid("args", "The answer names an unknown question.");
		const selected = new Set(item.optionIndexes);
		if (selected.size !== item.optionIndexes.length) throw invalid("args", "An option was selected more than once.");
		if (!question.multiSelect && item.optionIndexes.length > 1) throw invalid("args", "Choose only one option.");
		for (const index of item.optionIndexes) {
			if (index >= question.options.length) throw invalid("args", "An answer names an unknown option.");
		}
		const custom = item.text?.trim() ?? "";
		if (custom !== "" && item.optionIndexes.length > 0) throw invalid("args", "Choose an option or type a custom answer, not both.");
		if (custom === "" && item.optionIndexes.length === 0) throw invalid("args", "Answer every question or type a custom answer.");
	}
	if (seen.size !== input.questions.length) throw invalid("args", "Answer every question exactly once.");
}

export const Questionnaire = rpivAskUserQuestionPlugin.request("questionnaire", {
	version: 1,
	input: QuestionnaireInput,
	answer: QuestionnaireAnswer,
	workerRaise: true,
	answeredBy: { atLeast: participant },
	describe: ({ questions }) => questions.map((question) => question.question).join("\n"),
	validateAnswer: (input, answer) => validateQuestionnaireAnswer(input, answer),
	waiting: "Waiting for questionnaire answers",
});
