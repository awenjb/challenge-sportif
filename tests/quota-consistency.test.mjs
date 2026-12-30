import { test } from 'node:test'
import assert from 'node:assert/strict'
import { DecimalSum } from '../src/decimal-sum.mjs'
import { scoreBreakdown, quotaState, rulePoints } from '../src/scoring.mjs'
import { automaticBonusRows } from '../src/automatic-bonus.mjs'

const walk = { id: 'walk', units_per_point: 1, full_rate_limit: 30, excess_rate: 0 }
const row = (quantity, date = '2026-12-29', rule_id = 'walk') => ({
  id: String(quantity) + date + rule_id,
  activity_date: date,
  rule_id,
  quantity
})
const bonus = (criterion, threshold = 1) => ({
  id: criterion,
  title: criterion,
  enabled: true,
  points: 5,
  starts_on: '2026-12-28',
  ends_on: '2027-01-10',
  criterion,
  threshold,
  frequency: 'daily',
  weekdays: [1, 2, 3, 4, 5, 6, 7],
  min_quantity: 0,
  selected_rule_ids: ['walk']
})

test('decimal summation preserves exact equality including scientific notation', () => {
  const sum = new DecimalSum()
  sum.add(0.2).add(25.9).add(3.9)
  assert.equal(sum.value, 30)
  const tiny = new DecimalSum()
  for (let i = 0; i < 1000; i++) tiny.add(1e-7)
  assert.equal(tiny.value, 0.0001)
  assert.equal(new DecimalSum().add(1).merge(tiny).value, 1.0001)
})

test('displayed distance and quota bonuses agree on decimal boundaries', () => {
  const history = [row(0.2), row(25.9, '2026-12-30'), row(3.9, '2026-12-31')]
  for (const activities of [history, [...history].reverse()]) {
    const [total] = scoreBreakdown(activities, [walk])
    assert.equal(total.quantity, 30)
    assert.equal(quotaState(total.quantity, total.points, walk).reached, true)
    assert.deepEqual(
      automaticBonusRows(activities, [bonus('weekly_quotas')], [walk]).map(
        (result) => result.activity_date
      ),
      ['2026-12-31']
    )
    assert.equal(automaticBonusRows(activities, [bonus('half_quotas')], [walk]).length, 1)
  }
  const short = [row(0.2), row(25.9), row(3.899999)]
  assert.equal(quotaState(scoreBreakdown(short, [walk])[0].quantity, 0, walk).reached, false)
  assert.equal(automaticBonusRows(short, [bonus('weekly_quotas')], [walk]).length, 0)
})

test('zero scoring limits do not count as achievements, positive caps still do', () => {
  const zeroDistance = { ...walk, full_rate_limit: 0, excess_rate: 1 }
  const zeroCap = { ...walk, full_rate_limit: null, weekly_points_cap: 0 }
  for (const rule of [zeroDistance, zeroCap]) {
    assert.equal(quotaState(100, rulePoints(100, rule), rule).reached, false)
    assert.equal(automaticBonusRows([row(100)], [bonus('weekly_quotas')], [rule]).length, 0)
    assert.equal(automaticBonusRows([row(100)], [bonus('half_quotas')], [rule]).length, 0)
  }
  assert.equal(rulePoints(100, zeroDistance), 100)
  assert.equal(rulePoints(100, zeroCap), 0)
  const cap = { ...walk, full_rate_limit: null, weekly_points_cap: 10 }
  assert.equal(quotaState(20, rulePoints(20, cap), cap).pointCap, true)
  assert.equal(quotaState(0, 0, cap).reached, false)
  assert.equal(quotaState(20, 9.9999, cap).pointCap, false)
})

test('daily aggregation counts multiple declarations and never repeats quota awards', () => {
  const rows = [row(20), row(20), row(100, '2026-12-31'), row(30, '2027-01-04')]
  assert.equal(automaticBonusRows(rows, [bonus('weekly_quotas')], [walk]).length, 2)
  assert.deepEqual(
    automaticBonusRows(rows, [bonus('selected_count', 2)], [walk]).map(
      (result) => result.activity_date
    ),
    ['2026-12-29']
  )
  assert.deepEqual(
    scoreBreakdown(rows, [walk]).map((r) => r.points),
    [30, 30]
  )
})
