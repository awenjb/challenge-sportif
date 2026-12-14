import { test } from 'node:test'
import assert from 'node:assert/strict'
import { sportKey } from '../src/sports-order.mjs'
test('patinage is a skate, not a swimmer', () => {
  for (const label of ['Patinage', 'Patinage sur glace', 'PATINAGE', 'Skating'])
    assert.equal(sportKey(label), 'skate')
  for (const label of ['Natation', 'Nage', 'Plongeon', 'Swimming'])
    assert.equal(sportKey(label), 'swim')
})
