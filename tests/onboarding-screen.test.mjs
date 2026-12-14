import { test } from 'node:test'
import assert from 'node:assert/strict'
import { onboardingScreen } from '../src/onboarding-screen.mjs'
const base = {
  page: 'challenge',
  ready: true,
  recovery: false,
  feedback: null,
  callbackPending: false,
  connected: true,
  event: true,
  team: false,
  bonus: false
}
test('confirmation, invitation, and dashboard are mutually exclusive', () => {
  assert.equal(onboardingScreen({ ...base, callbackPending: true }), 'checking')
  assert.equal(onboardingScreen({ ...base, feedback: 'confirmed' }), 'feedback')
  assert.equal(onboardingScreen(base), 'event')
  assert.equal(onboardingScreen({ ...base, event: false }), null)
})
test('an invitation without a session leaves the authentication form available', () => {
  assert.equal(onboardingScreen({ ...base, connected: false }), null)
  assert.equal(onboardingScreen({ ...base, connected: false, feedback: 'waiting' }), null)
  assert.equal(onboardingScreen({ ...base, connected: false, feedback: 'invalid' }), 'feedback')
})
test('team and bonus invitations take priority over unrelated edition content', () => {
  assert.equal(onboardingScreen({ ...base, event: false, team: true }), 'team')
  assert.equal(onboardingScreen({ ...base, event: false, bonus: true }), 'bonus')
  assert.equal(onboardingScreen({ ...base, team: true, bonus: true }), 'event')
})
test('other pages and password recovery keep their own navigation', () => {
  for (const page of ['privacy', 'account', 'home', 'help'])
    assert.equal(onboardingScreen({ ...base, page }), null)
  assert.equal(
    onboardingScreen({ ...base, page: 'help', feedback: 'confirmed', callbackPending: true }),
    null
  )
  assert.equal(onboardingScreen({ ...base, recovery: true, feedback: 'confirmed' }), null)
  assert.equal(onboardingScreen({ ...base, ready: false }), null)
  assert.equal(
    onboardingScreen({ ...base, page: 'home', event: false, feedback: 'confirmed' }),
    'feedback'
  )
})
