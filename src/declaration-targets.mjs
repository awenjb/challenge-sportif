// Only classic challenges are opted in by default. A program session is an
// individual training goal and must be explicitly selected.
export const defaultTargets = (options) =>
  options.filter((o) => o.kind === 'challenge').map(targetKey)
export const targetKey = (option) => option.kind + ':' + option.target_id
export function toggleTarget(options, selected, option, checked) {
  const key = targetKey(option)
  if (!checked) return selected.filter((id) => id !== key)
  // Multiple matching sessions in a program are alternative destinations.
  const sameEvent = new Set(options.filter((o) => o.event_id === option.event_id).map(targetKey))
  return [...selected.filter((id) => !sameEvent.has(id)), key]
}
export const selectedTargets = (options, selected) =>
  options
    .filter((o) => selected.includes(targetKey(o)))
    .map(({ kind, target_id }) => ({ kind, target_id }))
export function otherActiveEvents(events, origin, date, today) {
  return events.some(
    (e) =>
      e.id !== origin &&
      e.enrolled &&
      e.status === 'published' &&
      !e.archived &&
      e.starts_on <= today &&
      e.ends_on >= today &&
      e.starts_on <= date &&
      e.ends_on >= date
  )
}
