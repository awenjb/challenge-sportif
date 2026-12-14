import { weekStart } from './scoring.mjs'
const DAY = 86400000
const ms = (d) => Date.parse(d + 'T00:00:00Z')
const iso = (n) => new Date(n).toISOString().slice(0, 10)
export function addDays(d, n) {
  return iso(ms(d) + n * DAY)
}
export function elapsedDays(start, end) {
  return Math.max(0, Math.floor((ms(end) - ms(start)) / DAY) + 1)
}
// Sparse input: a day with only a QR bonus scores points but isn't a sporting day.
export function summarizeStats(stats) {
  const dates = stats.days
    .filter(
      (d) =>
        d.activities > 0 && d.activity_date >= stats.starts_on && d.activity_date <= stats.ends_on
    )
    .map((d) => d.activity_date)
    .sort()
  let current = 0,
    best = 0,
    previous = ''
  for (const d of dates) {
    current = previous && addDays(previous, 1) === d ? current + 1 : 1
    best = Math.max(best, current)
    previous = d
  }
  if (previous !== stats.ends_on && previous !== addDays(stats.ends_on, -1)) current = 0
  const weeks = new Map()
  let total = 0
  for (const d of stats.days) {
    const points = Number(d.sport_points) + Number(d.bonus_points)
    total += points
    const wk = weekStart(d.activity_date)
    weeks.set(wk, (weeks.get(wk) ?? 0) + points)
  }
  const bestWeek = [...weeks].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0] ?? null
  return {
    activeDays: dates.length,
    elapsed: elapsedDays(stats.starts_on, stats.ends_on),
    current,
    best,
    weekly: weeks,
    bestWeek,
    total
  }
}
// Cumulative points, sampled only for very long editions. Keep final date.
export function progression(stats) {
  const count = elapsedDays(stats.starts_on, stats.ends_on)
  if (!count) return []
  const step = Math.max(1, Math.ceil(count / 365))
  const source = [...stats.days].sort((a, b) => a.activity_date.localeCompare(b.activity_date))
  let index = 0,
    points = 0
  const output = []
  for (let i = 0; i < count; i += step) {
    const date = addDays(stats.starts_on, i)
    while (index < source.length && source[index].activity_date <= date) {
      points += Number(source[index].sport_points) + Number(source[index].bonus_points)
      index++
    }
    output.push({ date, points })
  }
  if (output.at(-1)?.date !== stats.ends_on) {
    while (index < source.length && source[index].activity_date <= stats.ends_on) {
      points += Number(source[index].sport_points) + Number(source[index].bonus_points)
      index++
    }
    output.push({ date: stats.ends_on, points })
  }
  return output
}
export function monthCells(month) {
  const first = month + '-01',
    start = weekStart(first)
  const d = new Date(ms(first))
  d.setUTCMonth(d.getUTCMonth() + 1)
  const end = iso(d.getTime() - DAY)
  return Array.from({ length: Math.ceil(elapsedDays(start, end) / 7) * 7 }, (_, i) => {
    const day = addDays(start, i)
    return day.startsWith(month) ? day : null
  })
}
export function shiftMonth(month, delta) {
  const d = new Date(ms(month + '-01'))
  d.setUTCMonth(d.getUTCMonth() + delta)
  return d.toISOString().slice(0, 7)
}
export function weekWindow(stats, offset = 0, size = 12) {
  if (!elapsedDays(stats.starts_on, stats.ends_on)) return []
  const first = weekStart(stats.starts_on),
    last = weekStart(stats.ends_on),
    count = Math.floor(elapsedDays(first, last) / 7) + 1
  const end = Math.max(0, count - offset * size),
    start = Math.max(0, end - size)
  const { weekly } = summarizeStats(stats)
  return Array.from({ length: end - start }, (_, i) => {
    const date = addDays(first, (start + i) * 7)
    return { date, points: weekly.get(date) ?? 0 }
  })
}

// The elapsed end is deliberately separate from the scheduled edition end.
// Keep each Monday slot fixed from the first day to the last scheduled day.
export function editionWeeks(stats, plannedEnd = stats.ends_on) {
  if (plannedEnd < stats.starts_on) return []
  const first = weekStart(stats.starts_on),
    last = weekStart(plannedEnd)
  const count = Math.floor((ms(last) - ms(first)) / (7 * DAY)) + 1
  const weekly = new Map()
  for (const day of stats.days) {
    const date = weekStart(day.activity_date)
    const row = weekly.get(date) ?? { sportPoints: 0, bonusPoints: 0 }
    row.sportPoints += Number(day.sport_points)
    row.bonusPoints += Number(day.bonus_points)
    weekly.set(date, row)
  }
  return Array.from({ length: count }, (_, i) => {
    const date = addDays(first, i * 7)
    const future = stats.ends_on < stats.starts_on || date > stats.ends_on
    const current = !future && stats.ends_on < plannedEnd && addDays(date, 6) >= stats.ends_on
    const { sportPoints, bonusPoints } = future
      ? { sportPoints: 0, bonusPoints: 0 }
      : (weekly.get(date) ?? { sportPoints: 0, bonusPoints: 0 })
    return { date, points: sportPoints + bonusPoints, sportPoints, bonusPoints, future, current }
  })
}

// The latest run is based on distinct sporting dates inside the bonus period.
// Today may still be completed; only an earlier missed day breaks an open run.
export function streakBonusProgress(stats, bonus, asOf = stats.ends_on) {
  const start = bonus.starts_on > stats.starts_on ? bonus.starts_on : stats.starts_on
  const end = bonus.ends_on < stats.ends_on ? bonus.ends_on : stats.ends_on
  const upcoming = end < start,
    ended = asOf > bonus.ends_on
  const goal = Number(bonus.threshold),
    earned = Number(bonus.earned_count)
  const dates = [
    ...new Set(
      stats.days
        .filter((d) => d.activities > 0 && d.activity_date >= start && d.activity_date <= end)
        .map((d) => d.activity_date)
    )
  ].sort()
  let run = 0,
    last = ''
  for (const d of dates) {
    run = last && addDays(last, 1) === d ? run + 1 : 1
    last = d
  }
  if (!last || (last !== end && (ended || last !== addDays(end, -1)))) run = 0
  const complete = bonus.frequency === 'once' && earned > 0
  const progress = complete
    ? goal
    : bonus.frequency === 'once'
      ? Math.min(run, goal)
      : run > 0
        ? run % goal || goal
        : 0
  return { progress, earned, complete, upcoming, ended }
}
