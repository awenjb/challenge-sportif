import test from 'node:test'
import assert from 'node:assert/strict'
import {
  collectMedals,
  decodeMedal,
  encodeMedal,
  generalIcons,
  sportIcons,
  finishes
} from '../src/success-medals.mjs'
test('medal choices round trip and old icons stay valid', () => {
  for (const key of [...Object.keys(generalIcons), ...Object.keys(sportIcons)])
    for (const finish of Object.keys(finishes))
      assert.deepEqual(decodeMedal(encodeMedal(key, finish)), { key, finish })
  assert.deepEqual(decodeMedal('star'), { key: 'star', finish: 'neutral' })
  assert.deepEqual(decodeMedal('bad:invalid'), { key: 'trophy', finish: 'neutral' })
})
test('collection has exactly one slot per definition, including locked and repeated', () => {
  const id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    other = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
  const rows = collectMedals(
    [{ id }, { id: other }],
    [
      { id: id + '-2026-11-01', activity_date: '2026-11-01' },
      { id: id + '-2026-11-08', activity_date: '2026-11-08' }
    ]
  )
  assert.deepEqual(rows, [
    { id, count: 2, latest: '2026-11-08' },
    { id: other, count: 0, latest: null }
  ])
})

test('gemstone finishes are named and remain distinct', () => {
  assert.deepEqual(Object.values(finishes), [
    'Neutre',
    'Bronze',
    'Argent',
    'Or',
    'Saphir',
    'Rubis',
    'Émeraude',
    'Améthyste',
    'Quartz rose'
  ])
  for (const finish of ['sapphire', 'ruby', 'emerald', 'amethyst', 'rose-quartz'])
    assert.equal(decodeMedal('sport-row:' + finish).finish, finish)
  assert.equal(decodeMedal('trophy:ruby:extra').finish, 'neutral')
})

test('new symbols round trip with all finishes', () => {
  for (const [key, label] of [
    ['droplet', 'Goutte d’eau'],
    ['flame-double', 'Flamme ardente'],
    ['waves', 'Vagues'],
    ['snowflake', 'Flocon'],
    ['sunrise', 'Lever du soleil'],
    ['moon', 'Lune'],
    ['hourglass', 'Sablier'],
    ['infinity', 'Infini'],
    ['footprints', 'Empreintes'],
    ['trend-up', 'Progression'],
    ['handshake', 'Poignée de main'],
    ['battery', 'Énergie']
  ]) {
    assert.equal(generalIcons[key], label)
    for (const finish of Object.keys(finishes))
      assert.deepEqual(decodeMedal(encodeMedal(key, finish)), { key, finish })
  }
  assert.equal(decodeMedal('flame:ruby').key, 'flame')
})
