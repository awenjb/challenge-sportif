import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  torontoDate,
  festiveTheme,
  effectiveEventTheme,
  watchTorontoDate
} from '../src/seasonal-theme.mjs'
test('annual holiday dates override any saved palette and restore it afterwards', () => {
  for (const year of [2026, 2027, 2032]) {
    for (const day of ['10-31', '12-24', '12-25']) {
      const expected = day === '10-31' ? 'halloween' : 'christmas'
      for (const saved of [
        undefined,
        'original',
        'forest',
        'christmas',
        'halloween',
        'signature',
        'rowing'
      ])
        assert.equal(effectiveEventTheme(saved, year + '-' + day), expected)
    }
    for (const day of ['10-30', '11-01', '12-23', '12-26', '01-01']) {
      assert.equal(festiveTheme(year + '-' + day), undefined)
      assert.equal(effectiveEventTheme('ocean', year + '-' + day), 'ocean')
      assert.equal(effectiveEventTheme('rowing', year + '-' + day), 'rowing')
      assert.equal(effectiveEventTheme(undefined, year + '-' + day), 'original')
      assert.equal(effectiveEventTheme('christmas', year + '-' + day), 'christmas')
    }
  }
  assert.equal(festiveTheme('12-25'), undefined)
})
test('Toronto midnight controls holiday transitions, not UTC midnight', () => {
  for (const [instant, expected, date] of [
    ['2026-10-31T03:59:59Z', undefined, '2026-10-30'],
    ['2026-10-31T04:00:00Z', 'halloween', '2026-10-31'],
    ['2026-11-01T04:00:00Z', undefined, '2026-11-01'],
    ['2026-12-24T04:59:59Z', undefined, '2026-12-23'],
    ['2026-12-24T05:00:00Z', 'christmas', '2026-12-24'],
    ['2026-12-25T05:00:00Z', 'christmas', '2026-12-25'],
    ['2026-12-26T04:59:59Z', 'christmas', '2026-12-25'],
    ['2026-12-26T05:00:00Z', undefined, '2026-12-26']
  ]) {
    const actual = torontoDate(new Date(instant))
    assert.equal(actual, date)
    assert.equal(festiveTheme(actual), expected)
  }
})
test('calendar updates when tab stays open or resumes; listeners cleaned up', () => {
  const w = new EventTarget(),
    d = new EventTarget()
  let tick,
    cleared = false,
    current = new Date('2026-12-24T04:59:59Z')
  w.setInterval = (fn, ms) => {
    assert.equal(ms, 60000)
    tick = fn
    return 9
  }
  w.clearInterval = (id) => {
    assert.equal(id, 9)
    cleared = true
  }
  const dates = []
  const stop = watchTorontoDate({
    window: w,
    document: d,
    onDate: (x) => dates.push(x),
    now: () => current
  })
  tick()
  w.dispatchEvent(new Event('focus'))
  d.dispatchEvent(new Event('visibilitychange'))
  current = new Date('2026-12-24T05:00:00Z')
  tick()
  tick()
  w.dispatchEvent(new Event('focus'))
  current = new Date('2026-12-25T05:00:00Z')
  w.dispatchEvent(new Event('focus'))
  current = new Date('2026-12-26T05:00:00Z')
  d.dispatchEvent(new Event('visibilitychange'))
  assert.deepEqual(dates, ['2026-12-23', '2026-12-24', '2026-12-25', '2026-12-26'])
  stop()
  assert.ok(cleared)
  w.dispatchEvent(new Event('focus'))
  d.dispatchEvent(new Event('visibilitychange'))
  assert.equal(dates.length, 4)
})
