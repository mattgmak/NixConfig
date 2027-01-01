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
import styles from "./web.module.css";

type Props = RequestFormProps<QuestionnaireInputValue, QuestionnaireAnswerValue>;
type Question = QuestionnaireInputValue["questions"][number];
type AnswerItem = QuestionnaireAnswerValue["answers"][number];

function answerText(question: Question, item: AnswerItem): string {
	const labels = item.optionIndexes.flatMap((optionIndex) => {
		const option = question.options[optionIndex];
		return option === undefined ? [] : [option.label];
	});
	return item.text?.trim() || labels.join(", ") || "No answer";
}

function AnsweredSummary({ input, answer }: { readonly input: QuestionnaireInputValue; readonly answer: QuestionnaireAnswerValue }) {
	return (
		<dl className={styles.answered} data-questionnaire-answer="">
			{input.questions.map((question, index) => {
				const item = answer.answers.find((candidate) => candidate.questionIndex === index);
				return (
					<div className={styles.answerItem} key={index}>
						<dt>{question.header ?? `Question ${index + 1}`}</dt>
						<dd>{item === undefined ? "No answer" : answerText(question, item)}</dd>
					</div>
				);
			})}
			{answer.note?.trim() ? (
				<div className={styles.answerItem}>
					<dt>Note</dt>
					<dd>{answer.note}</dd>
				</div>
			) : null}
		</dl>
	);
}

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
	if (!props.canAnswer && !props.refreshing) {
		if (props.status === "resolved" && props.mine) return <AnsweredSummary input={props.input} answer={props.mine} />;
		return null;
	}
	const disabled = !props.canAnswer || props.pending;
	return (
		<form className={styles.form} data-questionnaire-form="" aria-busy={props.pending} onSubmit={(event) => { event.preventDefault(); void submit(); }}>
			<div className={styles.questions}>
				{props.input.questions.map((question, index) => {
					const item = answer.answers.find((candidate) => candidate.questionIndex === index) ?? { questionIndex: index, optionIndexes: [], text: "" };
					return (
						<fieldset className={styles.question} key={index} disabled={disabled} aria-label={question.question}>
							<legend className={styles.legend}>{question.header ?? `Question ${index + 1}`}</legend>
							<div className={styles.options}>
								{question.options.map((option, optionIndex) => (
									<label className={styles.option} key={optionIndex}>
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
										<span className={styles.optionText}>
											<strong>{option.label}</strong>
											{option.description === "" ? null : <span className={styles.description}>{option.description}</span>}
											{option.preview === undefined ? null : <span className={styles.preview}>{option.preview}</span>}
										</span>
									</label>
								))}
							</div>
							<label className={styles.field}>
								<span className={styles.fieldLabel}>Custom answer</span>
								<input
									className={styles.input}
									type="text"
									value={item.text ?? ""}
									placeholder="Type something"
									aria-label={`Custom answer for question ${index + 1}`}
									onChange={(event) => changeItem(index, { ...item, optionIndexes: [], text: event.target.value })}
								/>
							</label>
						</fieldset>
					);
				})}
			</div>
			<label className={styles.field}>
				<span className={styles.fieldLabel}>Note (optional)</span>
				<textarea className={styles.textarea} rows={3} value={answer.note ?? ""} disabled={disabled} onChange={(event) => update({ ...answer, note: event.target.value })} />
			</label>
			{props.failed ? <p className={styles.error} role="alert">The answer could not be saved. Try again.</p> : null}
			{error === "" ? null : <p className={styles.error} role="alert">{error}</p>}
			<div className={styles.actions}>
				<button className={styles.button} type="submit" disabled={disabled}>Submit answers</button>
				<button className={styles.button} type="button" disabled={disabled} onClick={() => void props.decline().catch(() => setError("The decline could not be saved. Try again."))}>Decline</button>
			</div>
		</form>
	);
}

export default defineFacet((_host, self) => {
	requestForm(self, Questionnaire, QuestionnaireForm, { keepDraft: true });
});
