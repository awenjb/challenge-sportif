import {weekStart} from './scoring.mjs'
// Count eligible distinct dates, capped separately in every Monday-based week.
export function groupBonus(rows, points, minMembers, weeklyLimit = 1) {
  if (!(points > 0)) return 0
  const daysByWeek = new Map()
  for (const activity of rows) {
    if ((activity.group_member_ids?.length ?? 0) < minMembers) continue
    const week = weekStart(activity.activity_date)
    if (!daysByWeek.has(week)) daysByWeek.set(week, new Set())
    daysByWeek.get(week).add(activity.activity_date)
  }
  return [...daysByWeek.values()].reduce(
    (total, days) => total + Math.min(days.size, weeklyLimit) * Number(points), 0
  )
}
export function intensityDescription(label){
 const s=label.normalize('NFD').replace(/[\u0300-\u036f]/g,'').trim().toLowerCase()
 if(s==='intensite faible')return 'Effort léger : respiration presque normale, conversation et chant faciles (ex. mobilité douce, marche tranquille).'
 if(s==='intensite moderee')return 'Effort soutenu : respiration plus rapide, tu peux parler mais difficilement chanter (ex. danse active, vélo tranquille).'
 if(s==='intensite elevee')return 'Effort intense : respiration forte, seulement quelques mots possibles avant de reprendre ton souffle (ex. intervalles, circuit intense).'
 return ''
}
