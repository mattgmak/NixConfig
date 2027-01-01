# Structured user questions

Asks up to four structured questions in one non-blocking Pi Roam request. Each question has two to six labelled options and an optional custom answer; multi-select and an optional questionnaire note are supported.

`ask_user_question` returns the normal request receipt immediately. The person answers in the request card or sheet, and the checked answer is delivered to the conversation separately. The worker registers the request schema; the web facet supplies the form. No terminal questionnaire or RPC channel is required.

Run `npm test` for answer validation. Requires `pi.things` and `pi.harness`.
