import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  summarizeStats,
  progression,
  monthCells,
  weekWindow,
  elapsedDays,
  editionWeeks
} from '../src/profile-statistics.mjs'
const stats = {
  starts_on: '2026-11-30',
  ends_on: '2026-12-08',
  sports: [],
  days: [
    { activity_date: '2026-11-30', sport_points: 5, bonus_points: 10, activities: 2 },
    { activity_date: '2026-12-01', sport_points: 0, bonus_points: 0, activities: 1 },
    { activity_date: '2026-12-03', sport_points: 0, bonus_points: 10, activities: 0 },
    { activity_date: '2026-12-07', sport_points: 8, bonus_points: 0, activities: 1 }
  ]
}
test('sport-only active days, yesterday streak, Monday weeks, bonuses in points', () => {
  const s = summarizeStats(stats)
  assert.equal(s.activeDays, 3)
  assert.equal(s.elapsed, 9)
  assert.equal(s.current, 1)
  assert.equal(s.best, 2)
  assert.deepEqual(s.bestWeek, ['2026-11-30', 25])
  assert.equal(s.total, 33)
  assert.deepEqual(weekWindow(stats), [
    { date: '2026-11-30', points: 25 },
    { date: '2026-12-07', points: 8 }
  ])
  assert.equal(progression(stats).at(-1).points, 33)
  assert.equal(summarizeStats({ ...stats, ends_on: '2026-12-10' }).current, 0)
})
test('future, empty, leap year and long edition', () => {
  const future = { ...stats, starts_on: '2026-12-20', ends_on: '2026-12-19', days: [] }
  assert.equal(elapsedDays(future.starts_on, future.ends_on), 0)
  assert.deepEqual(progression(future), [])
  assert.deepEqual(weekWindow(future), [])
  assert.equal(summarizeStats(future).current, 0)
  assert.equal(monthCells('2024-02').filter(Boolean).length, 29)
  assert.equal(monthCells('2026-12')[0], null)
  const long = { ...stats, starts_on: '2020-01-01', ends_on: '2026-12-08' }
  assert.ok(progression(long).length <= 366)
  assert.equal(progression(long).at(-1).date, long.ends_on)
  assert.equal(weekWindow(long).length, 12)
  assert.equal(weekWindow(long, 1).length, 12)
})

test('all scheduled weeks remain visible from the beginning, including partial and empty weeks', () => {
  const end = '2026-12-27'
  const first = editionWeeks({ ...stats, ends_on: '2026-11-30', days: stats.days.slice(0, 1) }, end)
  assert.deepEqual(
    first.map((r) => r.date),
    ['2026-11-30', '2026-12-07', '2026-12-14', '2026-12-21']
  )
  assert.deepEqual(
    first.map((r) => r.future),
    [false, true, true, true]
  )
  assert.equal(first[0].points, 15)
  assert.equal(first[0].current, true)
  const later = editionWeeks(stats, end)
  assert.deepEqual(
    later.map((r) => r.date),
    first.map((r) => r.date)
  )
  assert.deepEqual(
    later.map((r) => r.points),
    [25, 8, 0, 0]
  )
  assert.deepEqual(
    later.map((r) => r.future),
    [false, false, true, true]
  )
  assert.equal(later[1].current, true)
  const done = editionWeeks({ ...stats, ends_on: end }, end)
  assert.ok(done.every((r) => !r.future && !r.current))
  assert.equal(done[2].points, 0)
})
test('scheduled weeks exist before the start and across calendar years', () => {
  const future = { starts_on: '2026-12-30', ends_on: '2026-12-02', sports: [], days: [] }
  const rows = editionWeeks(future, '2027-01-10')
  assert.deepEqual(
    rows.map((r) => r.date),
    ['2026-12-28', '2027-01-04']
  )
  assert.ok(rows.every((r) => r.future && r.points === 0))
  assert.deepEqual(editionWeeks(future), [])
})

test('weekly stacked points separate sports and bonuses without changing totals', () => {
  const rows = editionWeeks(stats, '2026-12-27')
  assert.deepEqual(
    rows.map((r) => [r.sportPoints, r.bonusPoints, r.points]),
    [
      [5, 20, 25],
      [8, 0, 8],
      [0, 0, 0],
      [0, 0, 0]
    ]
  )
  assert.ok(rows.every((r) => r.points === r.sportPoints + r.bonusPoints))
})

import { streakBonusProgress } from '../src/profile-statistics.mjs'
test('streak bonus progress respects dates, gaps, earned blocks and single awards', () => {
  const b = {
    id: 'b',
    title: 'Série',
    threshold: 3,
    points: 10,
    frequency: 'daily',
    starts_on: '2026-11-02',
    ends_on: '2026-11-20',
    earned_count: 1
  }
  const stats = {
    starts_on: '2026-11-01',
    ends_on: '2026-11-06',
    days: ['01', '02', '03', '04', '05'].map((d) => ({
      activity_date: '2026-11-' + d,
      activities: 1
    })),
    sports: []
  }
  assert.equal(streakBonusProgress(stats, b).progress, 1)
  assert.equal(streakBonusProgress({ ...stats, ends_on: '2026-11-07' }, b).progress, 0)
  assert.equal(streakBonusProgress(stats, { ...b, frequency: 'once' }).progress, 3)
  assert.equal(streakBonusProgress({ ...stats, ends_on: '2026-11-04' }, b).progress, 3)
  assert.equal(streakBonusProgress(stats, { ...b, starts_on: '2026-11-10' }).upcoming, true)
  assert.equal(streakBonusProgress(stats, { ...b, ends_on: '2026-11-04' }).progress, 3)
})

test('expired streak on the edition final date does not grant an extra day of grace', () => {
  const b = {
    id: 'b',
    title: 'Série',
    threshold: 3,
    points: 10,
    frequency: 'daily',
    starts_on: '2026-11-02',
    ends_on: '2026-11-06',
    earned_count: 1
  }
  const stats = {
    starts_on: '2026-11-02',
    ends_on: '2026-11-06',
    days: ['02', '03', '04', '05'].map((d) => ({ activity_date: '2026-11-' + d, activities: 1 })),
    sports: []
  }
  assert.equal(streakBonusProgress(stats, b, '2026-11-06').progress, 1)
  assert.deepEqual(streakBonusProgress(stats, b, '2026-11-07'), {
    progress: 0,
    earned: 1,
    complete: false,
    upcoming: false,
    ended: true
  })
  assert.equal(streakBonusProgress(stats, { ...b, frequency: 'once' }, '2026-11-07').progress, 3)
})
