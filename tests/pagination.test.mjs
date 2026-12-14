import { test } from 'node:test'
import assert from 'node:assert/strict'
import { fetchAllRows } from '../src/pagination.mjs'
test('loads more than 1000 rows even with a smaller server limit', async () => {
  const expected = Array.from({ length: 1251 }, (_, i) => i)
  const { data } = await fetchAllRows(
    async (from, to) => ({ data: expected.slice(from, Math.min(to + 1, from + 100)), error: null }),
    250
  )
  assert.deepEqual(data, expected)
})
test('empty response, network failure and stale scope', async () => {
  assert.deepEqual((await fetchAllRows(async () => ({ data: [], error: null }))).data, [])
  await assert.rejects(
    fetchAllRows(async () => ({ data: null, error: new Error('network') })),
    /network/
  )
  let current = true
  const result = await fetchAllRows(
    async () => {
      current = false
      return { data: [1], error: null }
    },
    250,
    () => current
  )
  assert.deepEqual(result.data, [])
})

test('duplicate activity IDs from overlapping pages are rejected', async () => {
  await assert.rejects(
    fetchAllRows(
      async (from) => ({
        data: from === 0 ? [{ id: 'a' }, { id: 'b' }] : [{ id: 'b' }],
        error: null
      }),
      2
    ),
    /historique a changé/
  )
})
test('a stale request does not publish an error in a new scope', async () => {
  let current = true
  const result = await fetchAllRows(
    async () => {
      current = false
      return { data: null, error: new Error('old request') }
    },
    250,
    () => current
  )
  assert.deepEqual(result, { data: [], error: null })
})
