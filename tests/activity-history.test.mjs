import { test } from 'node:test'
import assert from 'node:assert/strict'
import { applyActivityChange } from '../src/activity-history.mjs'
import { scoreBreakdown } from '../src/scoring.mjs'
import { automaticBonusRows } from '../src/automatic-bonus.mjs'

const walking = {
  id: 'walk',
  units_per_point: 1,
  full_rate_limit: 30,
  excess_rate: 0,
  weekly_points_cap: null
}
const course = {
  id: 'run',
  units_per_point: 1,
  full_rate_limit: null,
  excess_rate: 0
}
const activity = (id, quantity, activity_date = '2026-12-29', rule_id = 'walk') => ({
  id,
  quantity,
  activity_date,
  rule_id
})
const score = (rows) =>
  scoreBreakdown(rows, [walking, course]).reduce((total, row) => total + row.points, 0)

test('two 20 km walks and a following session update local score immediately without double-counting quota', () => {
  let rows = []
  rows = applyActivityChange(rows, 'a', activity('a', 20))
  assert.equal(score(rows), 20)
  rows = applyActivityChange(rows, 'b', activity('b', 20))
  assert.equal(score(rows), 30)
  const [detail] = scoreBreakdown(rows, [walking])
  assert.equal(detail.quantity, 40)
  assert.equal(detail.points, 30)
  const rules = [
    {
      id: 'quota-bonus',
      title: 'Quota atteint',
      points: 5,
      enabled: true,
      criterion: 'weekly_quotas',
      threshold: 1,
      frequency: 'daily',
      starts_on: '2026-12-28',
      ends_on: '2027-01-03'
    }
  ]
  assert.equal(automaticBonusRows(rows, rules, [walking]).length, 1)
  rows = applyActivityChange(rows, 'c', activity('c', 5, '2026-12-30', 'run'))
  assert.equal(score(rows), 35)
  assert.deepEqual(
    rows.map((row) => row.id),
    ['c', 'a', 'b']
  )
  // A re-delivered write response cannot duplicate the activity.
  rows = applyActivityChange(rows, 'c', activity('c', 5, '2026-12-30', 'run'))
  assert.equal(rows.length, 3)
  rows = applyActivityChange(rows, 'b', activity('b', 5))
  assert.equal(score(rows), 30)
  assert.equal(automaticBonusRows(rows, rules, [walking]).length, 0)
  rows = applyActivityChange(rows, 'a', null)
  assert.equal(score(rows), 10)
})
