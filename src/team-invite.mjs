// Use the existing invitation code; never join on navigation alone.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const codePattern = /^[0-9a-f]{32}$/i
export function teamInvitation(url) {
  const u = new URL(url),
    edition = u.searchParams.get('edition') ?? '',
    code = u.searchParams.get('team') ?? ''
  return uuid.test(edition) && codePattern.test(code) ? { edition, code: code.toLowerCase() } : null
}
export function teamInvitationLink(url, edition, code) {
  if (!uuid.test(edition) || !codePattern.test(code)) throw new Error('Invitation invalide')
  const u = new URL(url)
  u.search = ''
  u.hash = ''
  u.searchParams.set('edition', edition)
  u.searchParams.set('team', code.toLowerCase())
  return u.href
}
export function clearTeamInvitation(url) {
  const u = new URL(url)
  u.searchParams.delete('edition')
  u.searchParams.delete('team')
  return u.href
}
