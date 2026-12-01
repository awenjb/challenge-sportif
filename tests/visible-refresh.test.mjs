import { test } from 'node:test'
import assert from 'node:assert/strict'
import { startVisibleRefresh } from '../src/visible-refresh.mjs'

test('no hidden refresh; focus and visibility events do not duplicate a request', async () => {
  const document = new EventTarget()
  document.visibilityState = 'hidden'
  const window = new EventTarget()
  let timer
  window.setInterval = fn => { timer = fn; return 1 }
  window.clearInterval = () => { timer = null }
  let calls = 0
  let complete
  const stop = startVisibleRefresh({document,window,refresh:()=>{
    calls++
    return new Promise(resolve => { complete = resolve })
  }})
  timer()
  assert.equal(calls,0)
  document.visibilityState = 'visible'
  document.dispatchEvent(new Event('visibilitychange'))
  window.dispatchEvent(new Event('focus'))
  timer()
  assert.equal(calls,1)
  complete()
  await Promise.resolve()
  window.dispatchEvent(new Event('focus'))
  assert.equal(calls,1)
  stop()
  assert.equal(timer,null)
  document.dispatchEvent(new Event('visibilitychange'))
  assert.equal(calls,1)
})
