// Read the callback before Supabase removes the URL fragment.
export function authBaseUrl(value) {
  const u = new URL(value)
  if (u.hostname === 'awenjb.github.io') u.pathname = '/challenge-sportif/'
  else if (u.pathname.endsWith('/index.html'))
    u.pathname = u.pathname.slice(0, -'index.html'.length)
  u.search = ''
  u.hash = ''
  return u.href
}
export function authRedirect(base, kind) {
  const u = new URL(base)
  u.hash = ''
  u.searchParams.set('auth', kind)
  return u.href
}
export function authCallback(value) {
  const u = new URL(value),
    h = new URLSearchParams(u.hash.slice(1)),
    q = u.searchParams
  const type = h.get('type') ?? q.get('type'),
    marker = q.get('auth')
  const error = h.has('error') || h.has('error_code') || q.has('error') || q.has('error_code')
  const token = h.get('access_token'),
    code = q.has('code')
  const kind =
    type === 'recovery' || marker === 'recovery'
      ? 'recovery'
      : type === 'signup' || type === 'email' || marker === 'confirm'
        ? 'confirm'
        : null
  return { kind, error, token, code, active: !!(kind || error) }
}
export function callbackOutcome(callback, session) {
  if (!callback.active) return null
  if (callback.error) return 'invalid'
  if (callback.kind === 'recovery')
    return session && callback.token === session.access_token ? 'recovery' : 'check'
  if (
    callback.kind === 'confirm' &&
    callback.token &&
    session?.access_token === callback.token &&
    session.user?.email_confirmed_at
  )
    return 'confirmed'
  return 'check'
}
export function clearAuthCallback(value) {
  const u = new URL(value)
  for (const k of ['auth', 'error', 'error_code', 'error_description', 'type', 'code'])
    u.searchParams.delete(k)
  const h = new URLSearchParams(u.hash.slice(1))
  if (['access_token', 'refresh_token', 'error', 'error_code', 'type'].some((k) => h.has(k)))
    u.hash = ''
  return u.href
}
