import { test } from 'node:test'
import assert from 'node:assert/strict'
import { automaticBonusRows } from '../src/automatic-bonus.mjs'
const base = {
  id: 'r',
  title: 'Marche',
  rule_id: 'walk',
  min_quantity: 3,
  points: 5,
  starts_on: '2026-11-21',
  ends_on: '2026-11-24',
  weekdays: [1, 2, 3, 4, 5, 6, 7],
  frequency: 'daily',
  enabled: true
}
const activities = [
  { rule_id: 'walk', activity_date: '2026-11-21', quantity: 1 },
  { rule_id: 'walk', activity_date: '2026-11-21', quantity: 2 },
  { rule_id: 'walk', activity_date: '2026-11-22', quantity: 4 },
  { rule_id: 'bike', activity_date: '2026-11-23', quantity: 40 },
  { rule_id: 'walk', activity_date: '2026-11-25', quantity: 5 }
]
test('daily quantities, once, day restriction, all sports, disable', () => {
  assert.deepEqual(
    automaticBonusRows(activities, [base]).map((x) => x.activity_date),
    ['2026-11-22', '2026-11-21']
  )
  assert.equal(
    automaticBonusRows(activities, [{ ...base, frequency: 'once' }])[0].activity_date,
    '2026-11-21'
  )
  assert.equal(automaticBonusRows(activities, [{ ...base, weekdays: [7] }]).length, 1)
  assert.equal(
    automaticBonusRows(activities, [{ ...base, rule_id: null, min_quantity: 0 }]).length,
    3
  )
  assert.equal(automaticBonusRows(activities, [{ ...base, enabled: false }]).length, 0)
})

test('progress bonuses count distinct days, Monday weeks and nonoverlapping streaks', () => {
  const r = {
    ...base,
    rule_id: null,
    min_quantity: 0,
    starts_on: '2026-11-16',
    ends_on: '2026-11-30',
    threshold: 3
  }
  const a = ['16', '16', '17', '18', '19', '20', '21', '23', '24', '25'].map((d) => ({
    rule_id: 'walk',
    activity_date: '2026-11-' + d,
    quantity: 2
  }))
  assert.deepEqual(
    automaticBonusRows(a, [{ ...r, criterion: 'weekly_days' }]).map((x) => x.activity_date),
    ['2026-11-25', '2026-11-18']
  )
  assert.deepEqual(
    automaticBonusRows(a, [{ ...r, criterion: 'streak' }]).map((x) => x.activity_date),
    ['2026-11-25', '2026-11-21', '2026-11-18']
  )
  assert.equal(automaticBonusRows(a, [{ ...r, criterion: 'streak', frequency: 'once' }]).length, 1)
  assert.deepEqual(
    automaticBonusRows(a, [
      {
        ...r,
        criterion: 'team_points',
        earned_team_rows: [{ id: 'team', activity_date: '2026-11-25', title: 'Equipe', points: 7 }]
      }
    ]).map((x) => x.points),
    [7]
  )
})

test('server team award points are numeric even if returned as strings', () => {
  const rows = automaticBonusRows(
    [],
    [
      {
        ...base,
        criterion: 'team_points',
        earned_team_rows: [{ id: 't', activity_date: '2026-11-21', title: 'Team', points: '20.5' }]
      }
    ]
  )
  assert.equal(
    rows.reduce((sum, r) => sum + r.points, 0),
    20.5
  )
})

test('weekly diversity, same-day diversity, points, half quotas and selected activity count', () => {
  const r = {
    ...base,
    rule_id: null,
    min_quantity: 0,
    starts_on: '2026-11-16',
    ends_on: '2026-11-30',
    threshold: 3
  }
  const rules = ['walk', 'bike', 'row'].map((id) => ({
    id,
    units_per_point: 1,
    full_rate_limit: 10,
    excess_rate: 0.5
  }))
  const a = ['16', '17', '23', '24'].flatMap((d) =>
    rules.map((s) => ({ rule_id: s.id, activity_date: '2026-11-' + d, quantity: 5 }))
  )
  for (const criterion of [
    'weekly_diversity',
    'daily_diversity',
    'half_quotas',
    'selected_count'
  ]) {
    assert.deepEqual(
      automaticBonusRows(
        a,
        [{ ...r, criterion, selected_rule_ids: ['walk', 'bike', 'row'] }],
        rules
      ).map((x) => x.activity_date),
      ['2026-11-23', '2026-11-16']
    )
  }
  assert.deepEqual(
    automaticBonusRows(a, [{ ...r, criterion: 'weekly_quotas' }], rules).map(
      (x) => x.activity_date
    ),
    ['2026-11-24', '2026-11-17']
  )
  assert.deepEqual(
    automaticBonusRows(a, [{ ...r, criterion: 'weekly_points', threshold: 30 }], rules).map(
      (x) => x.activity_date
    ),
    ['2026-11-24', '2026-11-17']
  )
  assert.equal(
    automaticBonusRows(a, [{ ...r, criterion: 'event_diversity', frequency: 'once' }], rules)
      .length,
    1
  )
  assert.equal(
    automaticBonusRows(
      a,
      [{ ...r, criterion: 'selected_count', selected_rule_ids: ['walk'] }],
      rules
    ).length,
    0
  )
})

test('extended bonus results are order-independent, use real scoring and keep input unchanged', () => {
  const r = {
    ...base,
    rule_id: null,
    min_quantity: 0,
    starts_on: '2026-11-17',
    ends_on: '2026-11-30',
    threshold: 2
  }
  const rules = [{ id: 'walk', units_per_point: 1, full_rate_limit: 10, excess_rate: 0.5 }]
  const a = [
    { rule_id: 'walk', activity_date: '2026-11-18', quantity: 2 },
    { rule_id: 'walk', activity_date: '2026-11-16', quantity: 10 },
    { rule_id: 'walk', activity_date: '2026-11-17', quantity: 2 }
  ]
  const before = JSON.stringify(a)
  assert.deepEqual(
    automaticBonusRows(a, [{ ...r, criterion: 'weekly_points' }], rules).map(
      (x) => x.activity_date
    ),
    ['2026-11-18']
  )
  assert.equal(JSON.stringify(a), before)
  assert.equal(
    automaticBonusRows(a, [{ ...r, criterion: 'weekly_quotas', threshold: 1 }], rules).length,
    1
  )
  assert.equal(
    automaticBonusRows(
      a,
      [{ ...r, criterion: 'selected_count', selected_rule_ids: ['walk'], enabled: false }],
      rules
    ).length,
    0
  )
})

test('deletion revokes diversity and quota rewards; weeks and point caps remain independent', () => {
  const r = {
    ...base,
    rule_id: null,
    min_quantity: 0,
    starts_on: '2026-11-16',
    ends_on: '2026-11-30',
    threshold: 3
  }
  const sports = ['walk', 'bike', 'row'].map((id) => ({
    id,
    units_per_point: 1,
    full_rate_limit: 10,
    excess_rate: 0,
    weekly_points_cap: 10
  }))
  const a = ['2026-11-22', '2026-11-23'].flatMap((activity_date) =>
    sports.map((s) => ({ activity_date, rule_id: s.id, quantity: 10 }))
  )
  for (const criterion of ['daily_diversity', 'weekly_diversity', 'half_quotas', 'weekly_quotas']) {
    assert.equal(automaticBonusRows(a, [{ ...r, criterion }], sports).length, 2)
    assert.deepEqual(
      automaticBonusRows(
        a.filter((x) => !(x.activity_date === '2026-11-22' && x.rule_id === 'row')),
        [{ ...r, criterion }],
        sports
      ).map((x) => x.activity_date),
      ['2026-11-23']
    )
  }
  assert.equal(
    automaticBonusRows(
      a.map((x) => ({ ...x, quantity: 100 })),
      [{ ...r, criterion: 'weekly_points', threshold: 31 }],
      sports
    ).length,
    0
  )
})
