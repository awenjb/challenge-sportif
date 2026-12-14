// Derive display-only team statistics from the official RPC values.
export function teamWeekRows(weeks, currentWeek) {
  return [...weeks]
    .sort((a, b) => a.week.localeCompare(b.week))
    .map((w, i) => {
      const sportPoints = Number(w.sport_points),
        bonusPoints = Number(w.bonus_points)
      return {
        week: w.week,
        index: i + 1,
        sportPoints,
        bonusPoints,
        points: sportPoints + bonusPoints,
        future: w.week > currentWeek,
        current: w.week === currentWeek
      }
    })
}
export function teamContributions(members, period) {
  const rows = members.map((m) => ({
    ...m,
    score: Number(period === 'week' ? m.weekly_points : m.points)
  }))
  const total = rows.reduce((sum, m) => sum + m.score, 0)
  return rows
    .sort(
      (a, b) =>
        b.score - a.score || a.name.localeCompare(b.name, 'fr-CA') || a.id.localeCompare(b.id)
    )
    .map((m) => ({ ...m, share: total > 0 ? (m.score / total) * 100 : 0 }))
}

export function teamFinalSummary(weeks, honors) {
  const rows = teamWeekRows(weeks, '9999-12-31')
  const sportPoints = rows.reduce((s, w) => s + w.sportPoints, 0),
    bonusPoints = rows.reduce((s, w) => s + w.bonusPoints, 0)
  const bestWeek = rows.reduce(
    (best, w) => (w.points > 0 && (!best || w.points > best.points) ? w : best),
    null
  )
  return { sportPoints, bonusPoints, bestWeek, successCount: honors.length }
}
