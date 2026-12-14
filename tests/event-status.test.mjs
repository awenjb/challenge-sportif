import { test } from 'node:test'
import assert from 'node:assert/strict'
import { eventLifecycle } from '../src/event-status.mjs'
test('public status reflects dates and closure, not registration settings', () => {
  const event = { status: 'published', starts_on: '2026-12-01', ends_on: '2026-12-31' }
  assert.equal(eventLifecycle(event, '2026-11-30').label, 'À venir')
  assert.equal(eventLifecycle(event, '2026-12-31').label, 'En cours')
  assert.equal(eventLifecycle(event, '2027-01-01').label, 'Clôturé')
  assert.equal(eventLifecycle({ ...event, status: 'closed' }, '2026-12-02').label, 'Clôturé')
  assert.equal(eventLifecycle({ ...event, archived: true }, '2026-12-02').style, 'closed')
})
