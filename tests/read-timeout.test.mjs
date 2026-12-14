import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readWithTimeout } from '../src/read-timeout.mjs'
test('read deadline preserves successful response', async () => {
  const result = await readWithTimeout(
    { abortSignal: async () => ({ data: [1], error: null }) },
    100
  )
  assert.deepEqual(result, { data: [1], error: null })
})
test('hung read is aborted and rejects at deadline', async () => {
  let signal
  await assert.rejects(
    readWithTimeout(
      {
        abortSignal: (s) => {
          signal = s
          return new Promise(() => {})
        }
      },
      5
    ),
    /pris trop de temps/
  )
  assert.equal(signal.aborted, true)
})
test('parent cancellation aborts the read immediately', async () => {
  const parent = new AbortController()
  let signal
  const read = readWithTimeout(
    {
      abortSignal: (s) => {
        signal = s
        return new Promise(() => {})
      }
    },
    100,
    parent.signal
  )
  parent.abort()
  await assert.rejects(read, /annulé/)
  assert.equal(signal.aborted, true)
})
test('network errors are propagated without retrying a write', async () => {
  await assert.rejects(
    readWithTimeout(
      {
        abortSignal: async () => {
          throw Error('network')
        }
      },
      100
    ),
    /network/
  )
})

test('already cancelled parent never starts a new read', async () => {
  const parent = new AbortController()
  parent.abort()
  let called = false
  await assert.rejects(
    readWithTimeout(
      {
        abortSignal: async () => {
          called = true
          return { data: [], error: null }
        }
      },
      100,
      parent.signal
    ),
    /annulé/
  )
  assert.equal(called, false)
})
