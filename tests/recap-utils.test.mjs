import { test } from 'node:test'
import assert from 'node:assert/strict'
import { recapWeeks, recapDays, recapChange, recapSplit } from '../src/recap-utils.mjs'
test('week selection includes partial weeks and excludes the future', () => {
  assert.deepEqual(recapWeeks('2026-11-25', '2026-12-20', '2026-12-03'), [
    { week: '2026-11-23', number: 1 },
    { week: '2026-11-30', number: 2 }
  ])
  assert.deepEqual(recapWeeks('2026-12-10', '2026-12-20', '2026-12-03'), [])
  assert.equal(recapWeeks('2026-11-25', '2026-12-01', '2026-12-20').length, 2)
})
test('calendar never marks future or out-of-edition days active', () => {
  const d = recapDays('2026-11-30', '2026-12-01', '2026-12-03', [
    '2026-11-30',
    '2026-12-02',
    '2026-12-04'
  ])
  assert.deepEqual(
    d.map((x) => x.active),
    [false, false, true, false, false, false, false]
  )
  assert.deepEqual(
    d.map((x) => x.available),
    [false, true, true, true, false, false, false]
  )
})
test('weekly comparisons and zero scores', () => {
  assert.equal(recapChange(10, null), null)
  assert.deepEqual(recapChange(10, 0), { delta: 10, percent: null })
  assert.deepEqual(recapChange(15, 10), { delta: 5, percent: 50 })
  assert.equal(recapSplit(0, 0), 0)
  assert.equal(recapSplit(30, 10), 75)
})
