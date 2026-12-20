import { eventLifecycle } from './event-status.mjs'
const date = (v) => new Date(v + 'T00:00:00Z')
const full = new Intl.DateTimeFormat('fr-CA', {
  day: 'numeric',
  month: 'long',
  year: 'numeric',
  timeZone: 'UTC'
})
const month = new Intl.DateTimeFormat('fr-CA', { month: 'long', timeZone: 'UTC' })
export function formatEventDates(start, end) {
  const a = date(start),
    b = date(end)
  if (!Number.isFinite(+a) || !Number.isFinite(+b)) return start + ' au ' + end
  if (start === end) return full.format(a)
  if (a.getUTCFullYear() !== b.getUTCFullYear()) return full.format(a) + ' au ' + full.format(b)
  if (a.getUTCMonth() === b.getUTCMonth())
    return (
      a.getUTCDate() + ' au ' + b.getUTCDate() + ' ' + month.format(b) + ' ' + b.getUTCFullYear()
    )
  return a.getUTCDate() + ' ' + month.format(a) + ' au ' + full.format(b)
}
export function eventProgress(e, today) {
  const a = +date(e.starts_on),
    b = +date(e.ends_on),
    n = +date(today)
  if (![a, b, n].every(Number.isFinite) || b < a) return null
  const total = Math.round((b - a) / 86400000) + 1,
    day = Math.min(total, Math.max(0, Math.floor((n - a) / 86400000) + 1))
  return { day, total, finished: eventLifecycle(e, today).style === 'closed' }
}
export function eventFilter(e, today, f) {
  const s = eventLifecycle(e, today).label
  return (
    f === 'all' ||
    (f === 'active' && s === 'En cours') ||
    (f === 'upcoming' && s === 'À venir') ||
    (f === 'closed' && s === 'Clôturé')
  )
}
export function sortPortalEvents(events, today) {
  const p = (e) => (eventFilter(e, today, 'active') ? 0 : eventFilter(e, today, 'upcoming') ? 1 : 2)
  return [...events].sort(
    (a, b) =>
      p(a) - p(b) ||
      (p(a) === 2 ? b.ends_on.localeCompare(a.ends_on) : a.starts_on.localeCompare(b.starts_on)) ||
      a.id.localeCompare(b.id)
  )
}

// Only participants may see private results; public previews can also be disabled.
export function canPreviewClosedEvent(e) {
  return e.access_mode !== 'private' && e.outsider_preview !== false
}
// Stable request identity; draft events do not have an official ranking.
export function portalStatsIds(events) {
  return [...new Set(events.filter((e) => e.status !== 'draft').map((e) => e.id))].sort().join(',')
}

// Keep existing date formats and omit a repeated end date for single-day periods.
export function formatDateRange(start, end, separator = ' - ') {
  return start === end ? start : start + separator + end
}

// Keep legacy editions (without event_type) in the classic challenge category.
export const eventKinds = [
  {
    type: 'challenge',
    label: 'Challenges sportifs',
    singular: 'Challenge sportif',
    icon: 'trophy'
  },
  {
    type: 'program',
    label: 'Programmes d’entraînement',
    singular: 'Programme d’entraînement',
    icon: 'calendar'
  }
]

export function eventKind(e) {
  return e.event_type === 'program' ? 'program' : 'challenge'
}

// Reuse the same grouping in the catalogue, personal history and edition pickers.
// Preserve the ordering within each type and never hide legacy editions.
export function groupEventKinds(events, filter = 'all') {
  return eventKinds
    .filter((kind) => filter === 'all' || filter === kind.type)
    .map((kind) => ({ ...kind, events: events.filter((event) => eventKind(event) === kind.type) }))
    .filter((group) => group.events.length > 0)
}
