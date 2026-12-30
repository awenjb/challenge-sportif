import { test } from 'node:test'
import assert from 'node:assert/strict'
import { startVisibleRefresh, screenRefreshInterval } from '../src/visible-refresh.mjs'

test('no hidden refresh; focus and visibility events do not duplicate a request', async () => {
  const document = new EventTarget()
  document.visibilityState = 'hidden'
  const window = new EventTarget()
  let timer
  window.setInterval = (fn) => {
    timer = fn
    return 1
  }
  window.clearInterval = () => {
    timer = null
  }
  let calls = 0
  let complete
  const stop = startVisibleRefresh({
    document,
    window,
    refresh: () => {
      calls++
      return new Promise((resolve) => {
        complete = resolve
      })
    }
  })
  timer()
  assert.equal(calls, 0)
  document.visibilityState = 'visible'
  document.dispatchEvent(new Event('visibilitychange'))
  window.dispatchEvent(new Event('focus'))
  timer()
  assert.equal(calls, 1)
  complete()
  await Promise.resolve()
  window.dispatchEvent(new Event('focus'))
  assert.equal(calls, 1)
  stop()
  assert.equal(timer, null)
  document.dispatchEvent(new Event('visibilitychange'))
  assert.equal(calls, 1)
})

test('first scheduled tick refreshes after five minutes even if the response took time', async () => {
  const document = new EventTarget()
  document.visibilityState = 'visible'
  const window = new EventTarget()
  let timer
  window.setInterval = (fn) => {
    timer = fn
    return 1
  }
  window.clearInterval = () => {}
  const originalNow = Date.now
  let now = 1000
  Date.now = () => now
  let calls = 0
  let stop
  try {
    stop = startVisibleRefresh({
      document,
      window,
      refresh: async () => {
        calls++
        now += 300
      }
    })
    await Promise.resolve()
    now = 301000
    timer()
    assert.equal(calls, 2)
  } finally {
    stop?.()
    Date.now = originalNow
  }
})

test('rankings stay fresh while overview, management and finished editions poll less', () => {
  assert.equal(screenRefreshInterval('Classements'), 60000)
  assert.equal(screenRefreshInterval('Accueil'), 120000)
  assert.equal(screenRefreshInterval('Équipe'), 120000)
  assert.equal(screenRefreshInterval('Administration'), 300000)
  for (const s of ['Accueil', 'Équipe', 'Classements', 'Timeline'])
    assert.equal(screenRefreshInterval(s, true), 1800000)
})

test('focus can refresh sooner without duplicating requests', async () => {
  const document = new EventTarget()
  document.visibilityState = 'visible'
  const window = new EventTarget()
  window.setInterval = () => 1
  window.clearInterval = () => {}
  const originalNow = Date.now
  let now = 0
  Date.now = () => now
  let calls = 0
  let stop
  try {
    stop = startVisibleRefresh({
      document,
      window,
      interval: 60000,
      focusInterval: 15000,
      refresh: async () => {
        calls++
      }
    })
    await Promise.resolve()
    now = 14000
    window.dispatchEvent(new Event('focus'))
    assert.equal(calls, 1)
    now = 15000
    window.dispatchEvent(new Event('focus'))
    document.dispatchEvent(new Event('visibilitychange'))
    assert.equal(calls, 2)
  } finally {
    stop?.()
    Date.now = originalNow
  }
})
