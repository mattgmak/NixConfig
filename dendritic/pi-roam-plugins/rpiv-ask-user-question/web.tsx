import { defineFacet } from "@earendil-works/pi-roam/v1";
import { requestForm, type RequestFormProps } from "@earendil-works/pi-roam/v1/web";
import { useEffect, useState } from "react";
import {
	blankQuestionnaireAnswer,
	Questionnaire,
	validateQuestionnaireAnswer,
	type QuestionnaireAnswerValue,
	type QuestionnaireInputValue,
} from "./contract.ts";

type Props = RequestFormProps<QuestionnaireInputValue, QuestionnaireAnswerValue>;

function QuestionnaireForm(props: Props) {
	const [answer, setAnswer] = useState<QuestionnaireAnswerValue>(() => props.draft ?? blankQuestionnaireAnswer(props.input));
	const [error, setError] = useState("");
	useEffect(() => {
		setAnswer(props.draft ?? blankQuestionnaireAnswer(props.input));
	}, [props.request]);
	const update = (next: QuestionnaireAnswerValue) => {
		setAnswer(next);
		props.setDraft(next);
		setError("");
	};
	const changeItem = (index: number, next: QuestionnaireAnswerValue["answers"][number]) => {
		update({ ...answer, answers: answer.answers.map((item, position) => position === index ? next : item) });
	};
	const submit = async () => {
		try {
			validateQuestionnaireAnswer(props.input, answer);
			await props.answer(answer);
		} catch (cause) {
			setError(cause instanceof Error ? cause.message : String(cause));
		}
	};
	return (
		<form onSubmit={(event) => { event.preventDefault(); void submit(); }}>
			{props.why !== "" ? <p>{props.why}</p> : null}
			{props.input.questions.map((question, index) => {
				const item = answer.answers.find((candidate) => candidate.questionIndex === index) ?? { questionIndex: index, optionIndexes: [], text: "" };
				return (
					<fieldset key={index} disabled={!props.canAnswer || props.pending}>
						<legend>{question.header === undefined ? "" : `${question.header} — `}{question.question}</legend>
						{question.options.map((option, optionIndex) => (
							<label key={optionIndex} style={{ display: "block", margin: "0.4rem 0" }}>
								<input
									type={question.multiSelect ? "checkbox" : "radio"}
									name={`question-${index}`}
									checked={item.optionIndexes.includes(optionIndex)}
									onChange={() => {
										const selected = question.multiSelect
											? item.optionIndexes.includes(optionIndex)
												? item.optionIndexes.filter((value) => value !== optionIndex)
												: [...item.optionIndexes, optionIndex]
											: [optionIndex];
										changeItem(index, { ...item, optionIndexes: selected, text: "" });
									}}
								/>
								<strong>{option.label}</strong>
								{option.description === "" ? null : ` — ${option.description}`}
								{option.preview === undefined ? null : <pre>{option.preview}</pre>}
							</label>
						))}
						<label style={{ display: "block", marginTop: "0.4rem" }}>
							Custom answer
							<input
								type="text"
								value={item.text ?? ""}
								placeholder="Type something"
								onChange={(event) => changeItem(index, { ...item, optionIndexes: [], text: event.target.value })}
								style={{ display: "block", width: "100%" }}
							/>
						</label>
					</fieldset>
				);
			})}
			<label style={{ display: "block" }}>
				Note (optional)
				<textarea value={answer.note ?? ""} onChange={(event) => update({ ...answer, note: event.target.value })} />
			</label>
			{props.failed ? <p role="alert">The answer could not be saved. Try again.</p> : null}
			{error === "" ? null : <p role="alert">{error}</p>}
			<button type="submit" disabled={!props.canAnswer || props.pending}>Submit answers</button>
			<button type="button" disabled={!props.canAnswer || props.pending} onClick={() => void props.decline().catch(() => setError("The decline could not be saved. Try again."))}>Decline</button>
		</form>
	);
}

export default defineFacet((_host, self) => {
	requestForm(self, Questionnaire, QuestionnaireForm, { keepDraft: true });
});
