export function bonusToken(url) {
  const value = new URL(url).searchParams.get('bonus') ?? ''
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value) ? value : ''
}
export function bonusLink(url, token) {
  const u = new URL(url)
  u.search = ''
  u.hash = ''
  u.searchParams.set('bonus', token)
  return u.href
}
export function clearBonusLink(url) {
  const u = new URL(url)
  u.searchParams.delete('bonus')
  return u.href
}
