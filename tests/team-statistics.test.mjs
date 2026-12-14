import test from 'node:test'
import assert from 'node:assert/strict'
import { teamWeekRows, teamContributions } from '../src/team-statistics.mjs'
test('team weeks preserve all slots, chronological order and scoring split', () => {
  const weeks = [
    { week: '2026-11-09', sport_points: 0, bonus_points: 0 },
    { week: '2026-10-26', sport_points: 12.5, bonus_points: 5 },
    { week: '2026-11-02', sport_points: 8, bonus_points: 2 }
  ]
  const result = teamWeekRows(weeks, '2026-11-02')
  assert.deepEqual(
    result.map((w) => [w.index, w.points, w.future, w.current]),
    [
      [1, 17.5, false, false],
      [2, 10, false, true],
      [3, 0, true, false]
    ]
  )
  assert.equal(result[0].sportPoints, 12.5)
  assert.equal(result[0].bonusPoints, 5)
  assert.equal(weeks[0].week, '2026-11-09')
})
test('team contributions use the selected period and handle zero scores', () => {
  const members = [
    { id: 'a', name: 'Alice', points: 30, weekly_points: 2 },
    { id: 'b', name: 'Bob', points: 10, weekly_points: 6 },
    { id: 'c', name: 'Camille', points: 0, weekly_points: 0 }
  ]
  assert.deepEqual(
    teamContributions(members, 'edition').map((m) => [m.id, m.share]),
    [
      ['a', 75],
      ['b', 25],
      ['c', 0]
    ]
  )
  assert.deepEqual(
    teamContributions(members, 'week').map((m) => [m.id, m.share]),
    [
      ['b', 75],
      ['a', 25],
      ['c', 0]
    ]
  )
  assert.equal(teamContributions([{ ...members[2] }], 'week')[0].share, 0)
  assert.deepEqual(teamContributions([], 'week'), [])
  assert.equal(members[0].id, 'a')
})
