import assert from "node:assert/strict";
import test from "node:test";
import { blankQuestionnaireAnswer, validateQuestionnaireAnswer, type QuestionnaireInputValue } from "../contract.ts";

const input = {
	questions: [{
		question: "Which approach?",
		options: [{ label: "A", description: "first" }, { label: "B", description: "second" }],
	}],
} as QuestionnaireInputValue;

test("blank answers require a choice or custom text", () => {
	assert.throws(() => validateQuestionnaireAnswer(input, blankQuestionnaireAnswer(input)), /Answer every question/);
});

test("single and multi-select answers validate", () => {
	const single = blankQuestionnaireAnswer(input);
	single.answers[0] = { questionIndex: 0, optionIndexes: [1], text: "" };
	validateQuestionnaireAnswer(input, single);
	const multiInput = { questions: [{ ...input.questions[0], multiSelect: true }] } as QuestionnaireInputValue;
	const multi = blankQuestionnaireAnswer(multiInput);
	multi.answers[0] = { questionIndex: 0, optionIndexes: [0, 1], text: "" };
	validateQuestionnaireAnswer(multiInput, multi);
});

test("unknown and duplicate answers are rejected", () => {
	const answer = blankQuestionnaireAnswer(input);
	answer.answers[0] = { questionIndex: 4, optionIndexes: [], text: "custom" };
	assert.throws(() => validateQuestionnaireAnswer(input, answer), /unknown question/);
	const duplicate = blankQuestionnaireAnswer(input);
	duplicate.answers[0] = { questionIndex: 0, optionIndexes: [0, 0], text: "" };
	assert.throws(() => validateQuestionnaireAnswer(input, duplicate));
});
