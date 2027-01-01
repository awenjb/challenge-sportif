import { DecimalSum } from './decimal-sum.mjs'

// A percentage is weighted by the number of due sessions, not by event/month.
// An incomplete program must never round up to 100%.
export function adherence({ planned, completed, earned }) {
  if (!planned) return null
  return completed === planned ? 100 : Math.min(99.99, Math.round((10000 * earned) / planned) / 100)
}

export function overviewYears(data) {
  return [...new Set([data.today.slice(0, 4), ...data.months.map((m) => m.month.slice(0, 4))])]
    .sort()
    .reverse()
}

const blank = () => ({
  activities: 0,
  declarations: 0,
  shared: 0,
  active_days: 0,
  planned: 0,
  completed: 0,
  partial: 0,
  earned: 0,
  successes: 0
})

export function overviewPeriod(data, year = '') {
  const match = (m) => !year || m.month.startsWith(year + '-')
  const rows = data.months.filter(match)
  const totals = blank()
  for (const row of rows) {
    for (const key of Object.keys(totals)) totals[key] += Number(row[key] ?? 0)
  }
  const sports = new Map()
  for (const row of data.sports.filter(match)) {
    const key = JSON.stringify([row.kind, row.sport.toLowerCase(), row.unit.toLowerCase()])
    const entry = sports.get(key) ?? {
      kind: row.kind,
      sport: row.sport,
      unit: row.unit,
      declarations: 0,
      sum: new DecimalSum()
    }
    entry.declarations += Number(row.declarations)
    entry.sum.add(row.quantity)
    sports.set(key, entry)
  }
  const volumes = [...sports.values()]
    .map(({ sum, ...row }) => ({ ...row, quantity: sum.value }))
    .sort((a, b) => b.declarations - a.declarations || a.sport.localeCompare(b.sport, 'fr-CA'))
  // Calendar year or rolling last 12 calendar months, including zero months.
  const current = new Date(data.today.slice(0, 7) + '-01T12:00:00Z')
  const start = year ? new Date(year + '-01-01T12:00:00Z') : new Date(current)
  if (!year) start.setUTCMonth(start.getUTCMonth() - 11)
  const byMonth = new Map(rows.map((r) => [r.month, r]))
  const months = Array.from({ length: 12 }, (_, i) => {
    const date = new Date(start)
    date.setUTCMonth(date.getUTCMonth() + i)
    const month = date.toISOString().slice(0, 10)
    return { ...blank(), ...byMonth.get(month), month, future: date > current }
  })
  return { totals, volumes, months }
}
