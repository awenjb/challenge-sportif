import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  authBaseUrl,
  authRedirect,
  authCallback,
  callbackOutcome,
  clearAuthCallback
} from '../src/auth-flow.mjs'
const root = 'https://awenjb.github.io/challenge-sportif/'
test('auth redirects target GitHub Pages root and preserve invitation query', () => {
  assert.equal(authBaseUrl(root + 'index.html?foo=1#abc'), root)
  assert.equal(authBaseUrl('https://awenjb.github.io/'), root)
  assert.equal(authBaseUrl('http://localhost:5173/'), 'http://localhost:5173/')
  assert.equal(
    authRedirect(root + '?event=abc&eventCode=def', 'confirm'),
    root + '?event=abc&eventCode=def&auth=confirm'
  )
})
test('only verified matching session is reported as confirmed', () => {
  const cb = authCallback(root + '?auth=confirm#access_token=token&type=signup')
  const session = { access_token: 'token', user: { email_confirmed_at: '2026-12-03' } }
  assert.equal(callbackOutcome(cb, session), 'confirmed')
  assert.equal(callbackOutcome(cb, null), 'check')
  assert.equal(callbackOutcome(cb, { ...session, access_token: 'other' }), 'check')
  assert.equal(callbackOutcome(authCallback(root + '?auth=confirm'), session), 'check')
  assert.equal(
    callbackOutcome(
      authCallback(root + '?auth=confirm#error=access_denied&error_code=otp_expired'),
      session
    ),
    'invalid'
  )
  assert.equal(
    callbackOutcome(
      authCallback(root + '?auth=recovery#access_token=token&type=recovery'),
      session
    ),
    'recovery'
  )
  assert.equal(
    clearAuthCallback(root + '?event=abc&auth=confirm#access_token=token&type=signup'),
    root + '?event=abc'
  )
})
