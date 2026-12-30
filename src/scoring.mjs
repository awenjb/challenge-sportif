import { DecimalSum } from './decimal-sum.mjs'

// Aperçu seulement. Le résultat officiel est calculé dans PostgreSQL.
export function weeklyPoints(quantity, unitsPerPoint, fullRateLimit, excessRate = 0) {
  if (
    ![quantity, unitsPerPoint, excessRate].every(Number.isFinite) ||
    quantity < 0 ||
    unitsPerPoint <= 0 ||
    excessRate < 0 ||
    excessRate > 1 ||
    (fullRateLimit !== null && (!Number.isFinite(fullRateLimit) || fullRateLimit < 0))
  )
    throw new RangeError('Barème invalide')
  const full = fullRateLimit === null ? quantity : Math.min(quantity, fullRateLimit)
  return (full + (quantity - full) * excessRate) / unitsPerPoint
}
export function weekStart(date) {
  const d = new Date(date + 'T00:00:00Z')
  if (
    !/^\d{4}-\d{2}-\d{2}$/.test(date) ||
    !Number.isFinite(d.getTime()) ||
    d.toISOString().slice(0, 10) !== date
  )
    throw new RangeError('Date invalide')
  d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7))
  return d.toISOString().slice(0, 10)
}

// Weekly aggregate, identical ordering to SQL: tiers, rounding, points cap.
export function rulePoints(q, r) {
  const u = Number(r.units_per_point),
    l = r.full_rate_limit == null ? null : Number(r.full_rate_limit),
    x = Number(r.excess_rate ?? 0),
    l2 = r.second_rate_limit == null ? null : Number(r.second_rate_limit),
    x2 = Number(r.final_rate ?? 0),
    cap = r.weekly_points_cap == null ? null : Number(r.weekly_points_cap),
    mode = r.rounding ?? 'none'
  if (
    !Number.isFinite(q) ||
    q < 0 ||
    !Number.isFinite(u) ||
    u <= 0 ||
    !Number.isFinite(x) ||
    x < 0 ||
    x > 1 ||
    !Number.isFinite(x2) ||
    x2 < 0 ||
    x2 > 1 ||
    (l !== null && (!Number.isFinite(l) || l < 0)) ||
    (l2 !== null && (!Number.isFinite(l2) || l === null || l2 <= l)) ||
    (cap !== null && (!Number.isFinite(cap) || cap < 0)) ||
    !['none', 'floor', 'nearest'].includes(mode)
  )
    throw new RangeError('Barème invalide')
  const p =
    (Math.min(q, l ?? q) +
      Math.max(Math.min(q, l2 ?? q) - (l ?? q), 0) * x +
      (l2 === null ? 0 : Math.max(q - l2, 0) * x2)) /
    u
  const adjusted = p + Number.EPSILON * Math.max(1, p) * 4
  const rounded =
    mode === 'floor' ? Math.floor(adjusted) : mode === 'nearest' ? Math.floor(adjusted + 0.5) : p
  return Math.min(rounded, cap ?? rounded)
}

// A zero threshold can still disable scoring or start a reduced rate, but
// it is not an achievable quota. Match the SQL achievement rule.
export function quotaState(quantity, points, rule, fraction = 1) {
  const limit = Number(rule.full_rate_limit)
  const cap = Number(rule.weekly_points_cap)
  const volume = quantity > 0 && limit > 0 && quantity >= limit * fraction
  const target = cap * fraction
  // Only for calculated points: accept rounding at the scale of the numbers,
  // not a fixed epsilon which would accidentally complete tiny quotas.
  const roundingError = Number.EPSILON * Math.max(Math.abs(points), Math.abs(target)) * 4
  const pointCap = quantity > 0 && cap > 0 && (points >= target || target - points <= roundingError)
  return { volume, pointCap, reached: volume || pointCap }
}

// Aggregate across category and Monday-based week; do not mix units.
export function scoreBreakdown(activities, rules) {
  const byId = new Map(rules.map((r) => [r.id, r])),
    groups = new Map(),
    weeks = new Map()
  for (const a of activities) {
    const r = byId.get(a.rule_id)
    if (!r) continue
    if (!weeks.has(a.activity_date)) weeks.set(a.activity_date, weekStart(a.activity_date))
    const week = weeks.get(a.activity_date),
      key = a.rule_id + '|' + week
    const row = groups.get(key) ?? { rule_id: a.rule_id, week, sum: new DecimalSum() }
    row.sum.add(a.quantity)
    groups.set(key, row)
  }
  return [...groups.values()].map(({ rule_id, week, sum }) => {
    const quantity = sum.value
    return { rule_id, week, quantity, points: rulePoints(quantity, byId.get(rule_id)) }
  })
}
// Compare entire score before/after: handles changes of sport or week, including caps.
export function activityImpact(activities, rules, replacement) {
  const total = (rows) => scoreBreakdown(rows, rules).reduce((s, r) => s + r.points, 0)
  const before = total(activities)
  const after = total([...activities.filter((a) => a.id !== replacement.id), replacement])
  return { before, after, delta: after - before }
}
