// Relative feed labels use the challenge's Toronto calendar and actual
// submission/claim time where available. Date-only rows never imply an hour.
const DAY = 86400000
const calendar = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'America/Toronto',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit'
})
function dayNumber(value) {
  const parts = calendar.formatToParts(value)
  const part = (type) => Number(parts.find((p) => p.type === type)?.value)
  return Date.UTC(part('year'), part('month') - 1, part('day')) / DAY
}
export function relativeFeedTime(occurredAt, activityDate, now = Date.now()) {
  const current = new Date(now)
  const instant = occurredAt ? Date.parse(occurredAt) : NaN
  const known = Number.isFinite(instant)
  const date = known ? dayNumber(new Date(instant)) : Date.parse(activityDate + 'T00:00:00Z') / DAY
  const days = Math.max(0, dayNumber(current) - date)
  if (days === 1) return 'Hier'
  if (days > 1) return 'Il y a ' + days + ' jours'
  if (!known) return 'Aujourd’hui'
  const minutes = Math.max(0, Math.floor((current.getTime() - instant) / 60000))
  if (minutes === 0) return 'À l’instant'
  if (minutes < 60) return 'Il y a ' + minutes + ' minute' + (minutes === 1 ? '' : 's')
  const hours = Math.floor(minutes / 60)
  return 'Il y a ' + hours + ' heure' + (hours === 1 ? '' : 's')
}
