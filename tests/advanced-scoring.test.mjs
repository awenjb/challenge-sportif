import { test } from 'node:test'
import assert from 'node:assert/strict'
import { rulePoints, weeklyPoints } from '../src/scoring.mjs'
const r = { units_per_point: 3, full_rate_limit: 300, excess_rate: 0.5 }
test('backward-compatible scoring', () => {
  for (const q of [0, 60, 300, 360, 600])
    assert.equal(rulePoints(q, r), weeklyPoints(q, 3, 300, 0.5))
})
test('three tiers', () => {
  const rule = { ...r, second_rate_limit: 600, final_rate: 0.25 }
  assert.equal(rulePoints(720, rule), 160)
  assert.equal(rulePoints(600, rule), 150)
})
test('rounding and cap', () => {
  assert.equal(rulePoints(8, { ...r, rounding: 'floor' }), 2)
  assert.equal(rulePoints(8, { ...r, rounding: 'nearest' }), 3)
  assert.equal(rulePoints(720, { ...r, weekly_points_cap: 110 }), 110)
})
test('invalid second limit', () =>
  assert.throws(() => rulePoints(100, { ...r, second_rate_limit: 299 })))
