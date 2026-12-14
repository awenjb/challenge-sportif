import { weekStart, rulePoints } from './scoring.mjs'
export function automaticBonusRows(activities, rules, sportRules = []) {
  const sports = new Map(sportRules.map((r) => [r.id, r]))
  const output = []
  let chronological
  const weeks = new Map()
  const weekOf = (d) => {
    if (!weeks.has(d)) weeks.set(d, weekStart(d))
    return weeks.get(d)
  }
  for (const r of rules) {
    if (!r.enabled) continue
    if (r.criterion === 'team_points') {
      for (const row of r.earned_team_rows ?? [])
        output.push({ ...row, points: Number(row.points) })
      continue
    }
    if (
      [
        'weekly_diversity',
        'daily_diversity',
        'event_diversity',
        'weekly_points',
        'weekly_quotas',
        'half_quotas',
        'selected_count'
      ].includes(r.criterion)
    ) {
      const buckets = new Map(),
        raw = new Map(),
        seenWeeks = new Set(),
        dates = []
      const sorted = (chronological ??= [...activities].sort((a, b) =>
        a.activity_date.localeCompare(b.activity_date)
      ))
      const scoreBased = ['weekly_points', 'weekly_quotas', 'half_quotas'].includes(r.criterion)
      const selected = new Set(r.selected_rule_ids ?? [])
      const threshold = Number(r.threshold ?? 1)
      for (const a of sorted) {
        if (a.activity_date > r.ends_on) break
        const week = weekOf(a.activity_date),
          key = week + '|' + a.rule_id
        const prior = scoreBased ? (raw.get(key) ?? 0) : 0,
          next = prior + Number(a.quantity)
        if (scoreBased) raw.set(key, next)
        if (a.activity_date < r.starts_on) continue
        const bucket =
          r.criterion === 'event_diversity'
            ? r.starts_on
            : r.criterion === 'daily_diversity'
              ? a.activity_date
              : week
        const state = buckets.get(bucket) ?? {
          sports: new Set(),
          count: 0,
          points: 0,
          earned: false
        }
        buckets.set(bucket, state)
        if (state.earned) continue
        const sport = sports.get(a.rule_id)
        if (r.criterion === 'weekly_points' && sport)
          state.points += rulePoints(next, sport) - rulePoints(prior, sport)
        else if (r.criterion === 'weekly_quotas' || r.criterion === 'half_quotas') {
          const fraction = r.criterion === 'half_quotas' ? 0.5 : 1
          if (
            sport &&
            ((Number(sport.full_rate_limit) > 0 &&
              next >= Number(sport.full_rate_limit) * fraction) ||
              (Number(sport.weekly_points_cap) > 0 &&
                rulePoints(next, sport) >= Number(sport.weekly_points_cap) * fraction))
          )
            state.sports.add(a.rule_id)
        } else if (r.criterion === 'selected_count') {
          if (selected.has(a.rule_id)) state.count++
        } else state.sports.add(a.rule_id)
        const progress =
          r.criterion === 'weekly_points'
            ? state.points
            : r.criterion === 'selected_count'
              ? state.count
              : state.sports.size
        if (progress + 1e-9 >= threshold) {
          state.earned = true
          if (r.criterion !== 'daily_diversity' || !seenWeeks.has(week)) {
            dates.push(a.activity_date)
            seenWeeks.add(week)
          }
        }
      }
      for (const d of r.frequency === 'once' ? dates.slice(0, 1) : dates)
        output.push({
          id: r.id + '-' + d,
          activity_date: d,
          title: r.title,
          points: Number(r.points)
        })
      continue
    }
    const quantities = new Map()
    for (const a of activities) {
      if (
        a.activity_date < r.starts_on ||
        a.activity_date > r.ends_on ||
        (r.rule_id && a.rule_id !== r.rule_id)
      )
        continue
      const day = new Date(a.activity_date + 'T00:00:00Z').getUTCDay() || 7
      if (!r.weekdays.includes(day)) continue
      quantities.set(
        a.activity_date,
        (quantities.get(a.activity_date) ?? 0) + (r.rule_id ? Number(a.quantity) : 1)
      )
    }
    let dates = [...quantities]
      .filter(([, q]) => q + 1e-9 >= Number(r.min_quantity))
      .map(([d]) => d)
      .sort()
    if (r.criterion === 'weekly_days') {
      const weeks = new Map()
      dates = dates.filter((d) => {
        const w = weekOf(d),
          n = (weeks.get(w) ?? 0) + 1
        weeks.set(w, n)
        return n === Number(r.threshold)
      })
    } else if (r.criterion === 'streak') {
      let last = -Infinity,
        n = 0
      dates = dates.filter((d) => {
        const day = Date.parse(d + 'T00:00:00Z')
        n = day - last === 86400000 ? n + 1 : 1
        last = day
        return n % Number(r.threshold) === 0
      })
    }
    for (const d of r.frequency === 'once' ? dates.slice(0, 1) : dates)
      output.push({
        id: r.id + '-' + d,
        activity_date: d,
        title: r.title,
        points: Number(r.points)
      })
  }
  return output.sort(
    (a, b) => b.activity_date.localeCompare(a.activity_date) || a.id.localeCompare(b.id)
  )
}
