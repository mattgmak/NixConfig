import { defineFacet, withAbortSignal } from "@earendil-works/pi-roam/v1";
import { AgentConversation } from "@earendil-works/pi-roam/v1/sessions";
import { useAction, useHeld } from "@earendil-works/pi-roam/v1/web";
import { composerPart, type ComposerButtonProps } from "@earendil-works/pi-roam/v1/web/transcript";
import type { AssistantMessage, EntryRecord } from "@earendil-works/pi-roam/v1/worker";
import { useEffect, useMemo, useRef, useState } from "react";
import { TokenSpeedMeter, type TokenSnapshot } from "./engine.ts";
import styles from "./web.module.css";

const NO_READ = [] as const;

function TokenSpeedPart(_props: ComposerButtonProps) {
	const { where } = _props;
	const conversation = where.conversation;
	const params = where.session === undefined || conversation === undefined ? undefined : {
		session: where.session,
		conversation,
	};
	const hold = useHeld(AgentConversation, params, NO_READ);
	const reader = hold.kind === "ready" ? hold.held.can.read : undefined;
	const action = useAction(reader);
	const meter = useMemo(() => new TokenSpeedMeter(), [reader]);
	const lastMessage = useRef<AssistantMessage | undefined>(undefined);
	const [shown, setShown] = useState({ tps: 0, total: 0, streaming: false });

	useEffect(() => {
		if (reader === undefined) {
			setShown({ tps: 0, total: 0, streaming: false });
			return;
		}
		const currentReader = reader;
		const currentAction = action;
		const abort = new AbortController();
		let handle: { stop(): Promise<unknown> } | undefined;
		let disposed = false;
		let finalizingVersion = -1;
		let version = 0;
		lastMessage.current = undefined;
		const publish = () => {
			if (disposed) return;
			setShown({ tps: meter.streaming ? meter.lastTps : meter.averageAt(), total: meter.total, streaming: meter.streaming });
		};
		const finalize = async () => {
			if (disposed || finalizingVersion === version || !meter.streaming) return;
			const at = version;
			finalizingVersion = at;
			try {
				const result = await currentAction.overlap(async (context) => {
					const page = await currentReader.entries({ order: "descending", limit: 20 }, context);
					return finalMessageOf(page.items, conversation);
				});
				const finalMessage = result.kind === "done" ? result.value : undefined;
				if (!disposed && at === version) {
					meter.stop(Date.now(), finalMessage ?? lastMessage.current);
					publish();
				}
			} catch {
				if (!disposed && at === version) {
					meter.stop(Date.now(), lastMessage.current);
					publish();
				}
			} finally {
				if (finalizingVersion === at) finalizingVersion = -1;
			}
		};
		const receive = (value: unknown) => {
			const snapshot = snapshotOf(value);
			if (snapshot === undefined) {
				const docs = value !== null && typeof value === "object"
					? (value as { docs?: unknown }).docs
					: undefined;
				if (value === null || (docs !== undefined && liveStateOf(value)?.run === undefined)) void finalize();
				else publish();
				return;
			}
			version++;
			lastMessage.current = snapshot.message;
			meter.observe(snapshot);
			publish();
		};
		void currentAction.overlap((context) => currentReader.view.watch(withAbortSignal(abort.signal, context))).then((watched) => {
			if (disposed || watched.kind !== "done") return;
			handle = watched.value;
			receive(handleValue(handle));
			watched.value.start(async (call) => {
				if (disposed) return;
				if (call.kind === "value") receive(call.value);
				else void finalize();
			});
		});
		return () => {
			disposed = true;
			abort.abort();
			if (handle !== undefined) void handle.stop();
			if (meter.streaming) meter.stop(Date.now(), lastMessage.current);
		};
	}, [reader, action.overlap, meter, conversation]);

	if (params === undefined) return null;
	return (
		<span
			className={styles.figure}
			data-token-speed=""
			data-figure="token-speed"
			title={`${shown.total} output tokens; live 1000 ms sliding window`}
		>
			<span data-figure-value="">
				{shown.tps.toFixed(1)} tok/s
			</span>
		</span>
	);
}

/** The watch handle's current value is not a public property on every host version. */
function handleValue(handle: { stop(): Promise<unknown> }): unknown {
	return (handle as unknown as { value: unknown }).value;
}

type LiveLike = {
	readonly run?: unknown;
	readonly generation?: { readonly attempt?: number; readonly message?: AssistantMessage };
};

function liveStateOf(value: unknown): LiveLike | undefined {
	if (value === null || typeof value !== "object") return undefined;
	const docs = (value as { docs?: Record<string, unknown> }).docs;
	return docs?.["pi.live"] as LiveLike | undefined;
}

function snapshotOf(value: unknown): TokenSnapshot | undefined {
	const generation = liveStateOf(value)?.generation;
	return generation?.attempt === undefined || generation.message === undefined ? undefined : {
		attempt: generation.attempt,
		message: generation.message,
	};
}

function finalMessageOf(items: readonly unknown[], conversation: unknown): AssistantMessage | undefined {
	let found: { readonly id: number; readonly message: AssistantMessage } | undefined;
	for (const item of items) {
		const entry = item as EntryRecord;
		if (String(entry.conversationId) !== String(conversation)) continue;
		for (const message of entry.model ?? []) {
			if (message.role === "assistant" && message.usage?.output !== undefined && (found === undefined || entry.id > found.id))
				found = { id: entry.id, message };
		}
	}
	return found?.message;
}

export default defineFacet((_host, self) => {
	composerPart(self, { slot: "footer", part: "token-speed", component: TokenSpeedPart });
});
