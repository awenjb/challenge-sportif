import { weekStart } from './scoring.mjs'
import { addDays } from './profile-statistics.mjs'
export function recapWeeks(start, end, today) {
  const last = today < end ? today : end
  if (last < start) return []
  const first = weekStart(start),
    final = weekStart(last)
  const count =
    Math.round((Date.parse(final + 'T00:00:00Z') - Date.parse(first + 'T00:00:00Z')) / 604800000) +
    1
  return Array.from({ length: count }, (_, i) => ({ week: addDays(first, 7 * i), number: i + 1 }))
}
export function recapDays(week, start, end, activeDates) {
  const active = new Set(activeDates)
  return Array.from({ length: 7 }, (_, i) => {
    const date = addDays(week, i)
    return {
      date,
      available: date >= start && date <= end,
      active: date >= start && date <= end && active.has(date)
    }
  })
}
export function recapChange(points, previous) {
  if (previous == null) return null
  const delta = Number(points) - Number(previous)
  return {
    delta,
    percent: Number(previous) > 0 ? Math.round((delta / Number(previous)) * 100) : null
  }
}
export function recapSplit(sport, bonus) {
  const a = Math.max(0, Number(sport) || 0),
    b = Math.max(0, Number(bonus) || 0)
  return a + b > 0 ? (100 * a) / (a + b) : 0
}
