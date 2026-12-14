import test from 'node:test'
import assert from 'node:assert/strict'
import { relativeFeedTime } from '../src/feed-time.mjs'
const now = Date.parse('2026-12-02T20:00:00Z')
test('submission time, singular, plural and immediate', () => {
  for (const [minutes, label] of [
    [0, 'À l’instant'],
    [1, 'Il y a 1 minute'],
    [12, 'Il y a 12 minutes'],
    [60, 'Il y a 1 heure'],
    [180, 'Il y a 3 heures']
  ]) {
    assert.equal(
      relativeFeedTime(new Date(now - minutes * 60000).toISOString(), '2026-11-25', now),
      label
    )
  }
})
test('calendar dates in Toronto and date-only entries', () => {
  assert.equal(relativeFeedTime(null, '2026-12-02', now), 'Aujourd’hui')
  assert.equal(relativeFeedTime(null, '2026-12-01', now), 'Hier')
  assert.equal(relativeFeedTime(null, '2026-11-28', now), 'Il y a 4 jours')
  assert.equal(relativeFeedTime('2026-12-02T01:00:00Z', '2026-12-02', now), 'Hier')
  assert.equal(relativeFeedTime('2026-11-30T23:00:00Z', '2026-11-30', now), 'Il y a 2 jours')
})
test('Toronto midnight and daylight saving transitions', () => {
  assert.equal(
    relativeFeedTime(null, '2026-12-01', Date.parse('2026-12-02T04:59:00Z')),
    'Aujourd’hui'
  )
  assert.equal(relativeFeedTime(null, '2026-12-01', Date.parse('2026-12-02T05:00:00Z')), 'Hier')
  assert.equal(
    relativeFeedTime(null, '2026-03-07', Date.parse('2026-03-09T04:01:00Z')),
    'Il y a 2 jours'
  )
})
