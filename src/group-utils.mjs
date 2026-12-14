import { weekStart } from './scoring.mjs'
// Count eligible distinct dates, capped separately in every Monday-based week.
export function groupBonusRows(rows, points, minMembers, weeklyLimit = 1) {
  if (!(points > 0)) return []
  const daysByWeek = new Map()
  for (const activity of rows) {
    if ((activity.group_member_ids?.length ?? 0) < minMembers) continue
    const week = weekStart(activity.activity_date)
    if (!daysByWeek.has(week)) daysByWeek.set(week, new Set())
    daysByWeek.get(week).add(activity.activity_date)
  }
  // Match PostgreSQL: first eligible dates in each week, not declaration order.
  return [...daysByWeek.values()]
    .flatMap((days) =>
      [...days]
        .sort()
        .slice(0, Math.max(0, weeklyLimit))
        .map((activity_date) => ({
          id: 'group-' + activity_date,
          activity_date,
          title: 'Bonus de groupe',
          points: Number(points)
        }))
    )
    .sort((a, b) => b.activity_date.localeCompare(a.activity_date))
}
export function groupBonus(rows, points, minMembers, weeklyLimit = 1) {
  return groupBonusRows(rows, points, minMembers, weeklyLimit).reduce(
    (total, b) => total + b.points,
    0
  )
}
export function intensityDescription(label) {
  const s = label
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .trim()
    .toLowerCase()
  if (s === 'intensite faible')
    return 'Effort léger : respiration presque normale, conversation et chant faciles (ex. mobilité douce, marche tranquille).'
  if (s === 'intensite moderee')
    return 'Effort soutenu : respiration plus rapide, tu peux parler mais difficilement chanter (ex. danse active, vélo tranquille).'
  if (s === 'intensite elevee')
    return 'Effort intense : respiration forte, seulement quelques mots possibles avant de reprendre ton souffle (ex. intervalles, circuit intense).'
  return ''
}
