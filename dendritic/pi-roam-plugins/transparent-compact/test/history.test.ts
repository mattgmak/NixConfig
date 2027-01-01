import assert from "node:assert/strict"
import test from "node:test"
import { historyScopes } from "../tools.ts"

const records = new Map([
	[1, { parent: { conversationId: 2, at: 100 } }],
	[2, { parent: { conversationId: 3, at: 90 } }],
	[3, {}],
])
const tx = { conversation: async (id: number) => records.get(id) } as never

test("before caps every inherited scope", async () => {
	const scopes = await historyScopes(tx, 1 as never, 80 as never, true)
	assert.deepEqual(scopes, [
		{ conversation: 2, max: 79 },
		{ conversation: 3, max: 79 },
	])
})

test("before keeps the current scope when it starts after the parent", async () => {
	const scopes = await historyScopes(tx, 1 as never, 150 as never, true)
	assert.deepEqual(scopes, [
		{ conversation: 1, max: 149 },
		{ conversation: 2, max: 100 },
		{ conversation: 3, max: 90 },
	])
})

test("before one has no readable entries", async () => {
	assert.deepEqual(await historyScopes(tx, 1 as never, 1 as never, true), [])
})
