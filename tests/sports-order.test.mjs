import { test } from 'node:test'
import assert from 'node:assert/strict'
import { orderSports, sportKey } from '../src/sports-order.mjs'
test('intensities at end, low to high, sports alphabetically ordered', () => {
  const input = [
    'Intensité élevée',
    'Vélo',
    'Intensité modérée',
    'Aviron',
    'Intensité faible',
    'Ski'
  ].map((label) => ({ label }))
  assert.deepEqual(
    orderSports(input).map((x) => x.label),
    ['Aviron', 'Ski', 'Vélo', 'Intensité faible', 'Intensité modérée', 'Intensité élevée']
  )
  assert.equal(input[0].label, 'Intensité élevée')
})
test('accent and case tolerant, other labels unchanged', () => {
  const rows = [
    ' INTENSITE   MODEREE ',
    'Course',
    'Intensité faible',
    'Intensité élevée',
    'Yoga'
  ].map((label) => ({ label }))
  assert.deepEqual(
    orderSports(rows).map((x) => x.label),
    ['Course', 'Yoga', 'Intensité faible', ' INTENSITE   MODEREE ', 'Intensité élevée']
  )
})

test('new sport icons have a matching category', () => {
  for (const [sport, key] of [
    ['Kayak / canot', 'row'],
    ['Raquette', 'hike'],
    ['Pilates', 'yoga'],
    ['Corde à sauter', 'circuit'],
    ['Hockey', 'hockey'],
    ['Tennis', 'racket'],
    ['Soccer', 'ball'],
    ['Danse', 'dance']
  ])
    assert.equal(sportKey(sport), key)
})
