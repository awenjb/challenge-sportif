import test from 'node:test'
import assert from 'node:assert/strict'
import { rankingGaps } from '../src/ranking-utils.mjs'
const rows = [
  { id: 'a', points: 100, weekly_points: 40 },
  { id: 'b', points: 82, weekly_points: 30 },
  { id: 'c', points: 82, weekly_points: 20 },
  { id: 'd', points: 40, weekly_points: 10 }
]
test('gaps respect neighbours, ties, first and last positions', () => {
  assert.deepEqual(rankingGaps(rows, 'b', 'total'), {
    ahead: 18,
    behind: 0,
    leader: 18,
    position: 2,
    total: 4
  })
  assert.equal(rankingGaps(rows, 'a', 'total').ahead, null)
  assert.equal(rankingGaps(rows, 'd', 'total').behind, null)
  assert.equal(rankingGaps(rows, 'c', 'week').ahead, 10)
  assert.equal(rankingGaps(rows, 'c', 'quotas'), null)
  assert.equal(rankingGaps(rows, 'absent', 'total'), null)
  assert.equal(rankingGaps([{ id: 'a', points: null }], 'a', 'total'), null)
})
