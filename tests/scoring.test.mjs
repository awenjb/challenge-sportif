import { test } from 'node:test'
import assert from 'node:assert/strict'
import { weeklyPoints, weekStart } from '../src/scoring.mjs'
test('barèmes connus', () => {
  assert.equal(weeklyPoints(60, 3, 300), 20)
  assert.equal(weeklyPoints(15000, 250, 15000), 60)
  assert.equal(weeklyPoints(30, 3, null), 10)
  assert.equal(weeklyPoints(30, 6, null), 5)
  assert.equal(weeklyPoints(30, 15, null), 2)
  assert.equal(weeklyPoints(50, 0.5, 50), 100)
})
test('plafond et dégressivité', () => {
  assert.equal(weeklyPoints(90, 1, 75), 75)
  assert.equal(weeklyPoints(90, 1, 75, 0.5), 82.5)
  assert.equal(weeklyPoints(0, 1, 75), 0)
})
test('fraction conservée', () => assert.equal(weeklyPoints(1, 3, 300), 1 / 3))
test('semaine lundi-dimanche', () => {
  assert.equal(weekStart('2027-11-07'), '2027-11-01')
  assert.equal(weekStart('2027-11-08'), '2027-11-08')
  assert.equal(weekStart('2028-01-01'), '2027-12-27')
})
test('entrée invalide', () => {
  assert.throws(() => weeklyPoints(-1, 3, 300))
  assert.throws(() => weeklyPoints(1, 0, 300))
  assert.throws(() => weekStart('2027-02-30'))
})
