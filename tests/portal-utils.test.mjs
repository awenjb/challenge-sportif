import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  formatDateRange,
  formatEventDates,
  eventProgress,
  eventFilter,
  sortPortalEvents,
  canPreviewClosedEvent,
  portalStatsIds
} from '../src/portal-utils.mjs'
const e = { id: 'a', status: 'published', starts_on: '2026-12-01', ends_on: '2026-12-31' }
test('French date ranges', () => {
  assert.equal(formatEventDates(e.starts_on, e.ends_on), '1 au 31 décembre 2026')
  assert.equal(formatEventDates('2026-12-15', '2027-01-02'), '15 décembre 2026 au 2 janvier 2027')
})
test('calendar days inclusive', () => {
  assert.deepEqual(eventProgress(e, '2026-12-03'), { day: 3, total: 31, finished: false })
  assert.equal(eventProgress(e, '2026-11-30').day, 0)
  assert.equal(eventProgress(e, '2027-01-01').day, 31)
  assert.equal(eventProgress(e, '2027-01-01').finished, true)
})
test('catalogue lifecycle and ordering', () => {
  const b = { ...e, id: 'b', starts_on: '2027-01-01', ends_on: '2027-01-31' },
    c = { ...e, id: 'c', status: 'closed' }
  assert.equal(eventFilter(e, '2026-12-03', 'active'), true)
  assert.equal(eventFilter(b, '2026-12-03', 'upcoming'), true)
  assert.equal(eventFilter(c, '2026-12-03', 'closed'), true)
  assert.deepEqual(
    sortPortalEvents([c, b, e], '2026-12-03').map((x) => x.id),
    ['a', 'b', 'c']
  )
})

test('closed public event previews respect access settings', () => {
  assert.equal(canPreviewClosedEvent({ access_mode: 'public', outsider_preview: true }), true)
  assert.equal(canPreviewClosedEvent({ access_mode: 'public', outsider_preview: false }), false)
  assert.equal(canPreviewClosedEvent({ access_mode: 'private', outsider_preview: true }), false)
})
test('portal ranking requests are stable, unique and skip drafts', () => {
  const draft = { ...e, id: 'draft', status: 'draft' },
    closed = { ...e, id: 'b', status: 'closed' }
  assert.equal(portalStatsIds([closed, e, draft, e]), 'a,b')
  assert.equal(portalStatsIds([draft]), '')
  assert.equal(portalStatsIds([]), '')
})

test('one-day challenges and rewards show just one date', () => {
  assert.equal(formatDateRange('2026-12-25', '2026-12-25'), '2026-12-25')
  assert.equal(formatDateRange('2026-12-25', '2026-12-25', ' au '), '2026-12-25')
  assert.equal(formatEventDates('2026-12-25', '2026-12-25'), '25 décembre 2026')
  assert.equal(formatDateRange('2026-12-24', '2026-12-25'), '2026-12-24 - 2026-12-25')
  assert.equal(formatDateRange('24 déc.', '25 déc.'), '24 déc. - 25 déc.')
})
