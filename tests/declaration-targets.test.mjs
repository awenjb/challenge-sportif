import test from 'node:test'
import assert from 'node:assert/strict'
import {
  defaultTargets,
  selectedTargets,
  toggleTarget,
  otherActiveEvents
} from '../src/declaration-targets.mjs'

const options = [
  { event_id: 'a', kind: 'challenge', target_id: 'r' },
  { event_id: 'b', kind: 'program', target_id: 's1' },
  { event_id: 'b', kind: 'program', target_id: 's2' }
]
test('classic challenges are selected automatically, training sessions remain optional', () => {
  assert.deepEqual(defaultTargets(options), ['challenge:r'])
  assert.deepEqual(defaultTargets([]), [])
  assert.deepEqual(selectedTargets(options, []), [])
  assert.deepEqual(selectedTargets(options, defaultTargets(options)), [
    { kind: 'challenge', target_id: 'r' }
  ])
})
test('only one session per program may be chosen, challenge choices stay independent', () => {
  const first = toggleTarget(options, defaultTargets(options), options[1], true)
  const second = toggleTarget(options, first, options[2], true)
  assert.deepEqual(second, ['challenge:r', 'program:s2'])
  assert.deepEqual(toggleTarget(options, second, options[0], false), ['program:s2'])
})
test('single enrollment, incompatible dates, archived and unjoined events skip target lookup', () => {
  const event = {
    id: 'a',
    enrolled: true,
    status: 'published',
    archived: false,
    starts_on: '2027-01-01',
    ends_on: '2027-01-31'
  }
  const eligible = (events) => otherActiveEvents(events, 'a', '2027-01-04', '2027-01-10')
  assert.equal(eligible([event]), false)
  assert.equal(eligible([event, { ...event, id: 'b', enrolled: false }]), false)
  assert.equal(eligible([event, { ...event, id: 'b', archived: true }]), false)
  assert.equal(eligible([event, { ...event, id: 'b', starts_on: '2027-01-05' }]), false)
  assert.equal(eligible([event, { ...event, id: 'b', ends_on: '2027-01-06' }]), false)
  assert.equal(eligible([event, { ...event, id: 'b' }]), true)
})
