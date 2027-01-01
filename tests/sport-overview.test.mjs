import test from 'node:test'
import assert from 'node:assert/strict'
import { adherence, overviewPeriod, overviewYears } from '../src/sport-overview.mjs'

const month = (month, extra) => ({
  month,
  activities: 0,
  declarations: 0,
  active_days: 0,
  planned: 0,
  completed: 0,
  partial: 0,
  earned: 0,
  successes: 0,
  ...extra
})
const data = {
  today: '2027-01-15',
  events: [],
  recent_successes: [],
  months: [
    month('2026-12-01', { activities: 3, active_days: 2, planned: 10, completed: 9, earned: 9 }),
    month('2027-01-01', {
      activities: 1,
      declarations: 1,
      active_days: 1,
      planned: 1,
      partial: 1,
      earned: 0.5,
      successes: 1
    })
  ],
  sports: [
    {
      month: '2026-12-01',
      kind: 'challenge',
      sport: 'Course',
      unit: 'km',
      declarations: 2,
      quantity: 0.1
    },
    {
      month: '2027-01-01',
      kind: 'challenge',
      sport: 'course',
      unit: 'km',
      declarations: 1,
      quantity: 0.2
    },
    {
      month: '2027-01-01',
      kind: 'challenge',
      sport: 'Course',
      unit: 'min',
      declarations: 1,
      quantity: 3
    },
    {
      month: '2027-01-01',
      kind: 'program',
      sport: 'Course',
      unit: 'km',
      declarations: 1,
      quantity: 4
    }
  ]
}
test('all-time overview weights session adherence and does not mix sports, units or sources', () => {
  const { totals, volumes, months } = overviewPeriod(data)
  assert.equal(totals.active_days, 3)
  assert.equal(totals.activities, 4)
  assert.equal(adherence(totals), 86.36)
  assert.equal(volumes.length, 3)
  assert.equal(volumes.find((x) => x.kind === 'challenge' && x.unit === 'km').quantity, 0.3)
  assert.equal(months[0].month, '2026-02-01')
  assert.equal(months[11].month, '2027-01-01')
})
test('yearly scope fills gaps and marks future months, without changing history', () => {
  const { totals, months, volumes } = overviewPeriod(data, '2027')
  assert.deepEqual(overviewYears(data), ['2027', '2026'])
  assert.equal(totals.activities, 1)
  assert.equal(totals.successes, 1)
  assert.equal(adherence(totals), 50)
  assert.equal(months[0].future, false)
  assert.equal(months[1].future, true)
  assert.equal(volumes.find((x) => x.kind === 'challenge' && x.unit === 'km').quantity, 0.2)
})
test('empty period has no adherence; incomplete sessions never round to 100%', () => {
  const { totals, volumes } = overviewPeriod({ ...data, months: [], sports: [] })
  assert.equal(adherence(totals), null)
  assert.equal(volumes.length, 0)
  assert.equal(adherence({ planned: 10, completed: 9, earned: 9.9999 }), 99.99)
  assert.equal(adherence({ planned: 10, completed: 10, earned: 10 }), 100)
})
test('a shared workout has one count and one physical volume', () => {
  const shared = {
    ...data,
    months: [month('2027-01-01', { activities: 1, declarations: 1, shared: 1 })],
    sports: [
      {
        month: '2027-01-01',
        kind: 'shared',
        sport: 'Course',
        unit: 'km',
        declarations: 1,
        quantity: 20
      }
    ]
  }
  const { totals, volumes, months } = overviewPeriod(shared, '2027')
  assert.equal(totals.activities + totals.declarations + totals.shared, 3)
  assert.equal(volumes[0].quantity, 20)
  assert.equal(volumes[0].declarations, 1)
  assert.equal(months[0].shared, 1)
})
