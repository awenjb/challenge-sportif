import { test } from 'node:test'
import assert from 'node:assert/strict'
import { bonusToken, bonusLink, clearBonusLink } from '../src/bonus-utils.mjs'
test('QR links preserve deployment path and discard unrelated URL secrets', () => {
  const id = '11111111-2222-3333-4444-555555555555',
    base = 'https://example.org/challenge-sportif/?x=1#secret'
  const link = bonusLink(base, id)
  assert.equal(link, 'https://example.org/challenge-sportif/?bonus=' + id)
  assert.equal(bonusToken(link), id)
  assert.equal(clearBonusLink(link), 'https://example.org/challenge-sportif/')
  assert.equal(bonusToken('https://example.org/?bonus=invalid'), '')
})
