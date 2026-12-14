import { test } from 'node:test'
import assert from 'node:assert/strict'
import { scoreBreakdown, activityImpact } from '../src/scoring.mjs'
const rules = [
  {
    id: 'bike',
    units_per_point: 3,
    full_rate_limit: 300,
    excess_rate: 0.5,
    second_rate_limit: 600,
    final_rate: 0.25
  },
  { id: 'run', units_per_point: 1, full_rate_limit: 75, excess_rate: 0 }
]
const a = (id, rule_id, activity_date, quantity) => ({ id, rule_id, activity_date, quantity })
test('category and weeks are independently aggregated', () => {
  const rows = scoreBreakdown(
    [
      a('1', 'bike', '2026-12-05', 300),
      a('2', 'bike', '2026-12-06', 60),
      a('3', 'bike', '2026-12-07', 60),
      a('4', 'run', '2026-12-06', 10)
    ],
    rules
  )
  assert.deepEqual(
    rows.map((r) => [r.week, r.quantity, r.points]),
    [
      ['2026-11-30', 360, 110],
      ['2026-12-07', 60, 20],
      ['2026-11-30', 10, 10]
    ]
  )
})
test('editing an existing activity shows actual delta, not new activity contribution', () => {
  const rows = [a('1', 'bike', '2026-12-05', 300), a('2', 'bike', '2026-12-06', 60)]
  assert.deepEqual(activityImpact(rows, rules, a('2', 'bike', '2026-12-06', 30)), {
    before: 110,
    after: 105,
    delta: -5
  })
  assert.deepEqual(activityImpact(rows, rules, a('2', 'run', '2026-12-07', 30)), {
    before: 110,
    after: 130,
    delta: 20
  })
})
test('weekly rounding after aggregate, not per activity', () => {
  const r = [{ ...rules[0], rounding: 'floor' }]
  assert.equal(
    scoreBreakdown([a('1', 'bike', '2026-12-01', 2), a('2', 'bike', '2026-12-01', 2)], r)[0].points,
    1
  )
})
test('cap resets the following Monday', () => {
  const r = [{ ...rules[0], weekly_points_cap: 100 }]
  assert.deepEqual(
    scoreBreakdown([a('1', 'bike', '2026-12-06', 720), a('2', 'bike', '2026-12-07', 60)], r).map(
      (x) => x.points
    ),
    [100, 20]
  )
})
