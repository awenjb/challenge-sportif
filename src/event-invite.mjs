const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const codePattern = /^[0-9a-f]{32}$/i
export function eventInvitation(url) {
  const u = new URL(url),
    event = u.searchParams.get('event'),
    code = u.searchParams.get('eventCode')
  if (code && codePattern.test(code) && (!event || uuid.test(event)))
    return { event: event || null, code: code.toLowerCase() }
  return event && uuid.test(event) ? { event, code: null } : null
}
export function eventLink(url, event, code) {
  const u = new URL(url)
  u.search = ''
  u.hash = ''
  if (event) u.searchParams.set('event', event)
  if (code) u.searchParams.set('eventCode', code)
  return u.href
}
export function clearEventLink(url) {
  const u = new URL(url)
  u.searchParams.delete('event')
  u.searchParams.delete('eventCode')
  return u.href
}
export function validEventCode(code) {
  return codePattern.test(code.trim())
}

// Only trust the current authenticated account's loaded memberships, never the invitation itself.
export function enrolledEventId(invitation, editions, contextOwner, userId, suspended = false) {
  if (!invitation?.event || !userId || contextOwner !== userId || suspended) return null
  return (
    editions.find(
      (e) => e.enrolled === true && e.id.toLowerCase() === invitation.event.toLowerCase()
    )?.id ?? null
  )
}
