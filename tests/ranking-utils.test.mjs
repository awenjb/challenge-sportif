import test from 'node:test'
import assert from 'node:assert/strict'
import { sortRankRows, rankMovement, rankingWindow } from '../src/ranking-utils.mjs'
test('server positions take precedence over locale sorting and do not mutate rows', () => {
  const rows = [
    {
      id: 'a',
      name: 'A',
      points: 20,
      weekly_points: 5,
      quota_count: 0,
      total_rank: 2,
      weekly_rank: 1,
      quota_rank: 2
    },
    {
      id: 'b',
      name: 'B',
      points: 20,
      weekly_points: 5,
      quota_count: 0,
      total_rank: 1,
      weekly_rank: 2,
      quota_rank: 1
    }
  ]
  assert.deepEqual(
    sortRankRows(rows, 'total').map((r) => r.id),
    ['b', 'a']
  )
  assert.deepEqual(
    sortRankRows(rows, 'week').map((r) => r.id),
    ['a', 'b']
  )
  assert.deepEqual(
    sortRankRows(rows, 'quotas').map((r) => r.id),
    ['b', 'a']
  )
  assert.equal(rows[0].id, 'a')
})
test('movement handles direction, zero, missing data and quotas', () => {
  const row = { rank_change: 2, weekly_rank_change: -1 }
  assert.equal(rankMovement(row, 'total').text, '↑ 2')
  assert.equal(rankMovement(row, 'week').text, '↓ 1')
  assert.equal(rankMovement(row, 'quotas'), null)
  assert.equal(rankMovement({}, 'week'), null)
  assert.equal(rankMovement({ rank_change: 0 }, 'total').kind, 'stable')
})

const ranked = Array.from({ length: 30 }, (_, i) => ({ id: String(i + 1) }))
test('around me preserves the absolute ranks with five neighbors on each side', () => {
  const view = rankingWindow(ranked, 'near', '18')
  assert.deepEqual(
    view.entries.map((e) => e.rank),
    [13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23]
  )
  assert.equal(view.ownRank, 18)
  assert.equal(view.entries[5].row.id, '18')
  assert.equal(view.fallback, false)
})
test('around me does not shift the window at either end', () => {
  assert.deepEqual(
    rankingWindow(ranked, 'near', '2').entries.map((e) => e.rank),
    [1, 2, 3, 4, 5, 6, 7]
  )
  assert.deepEqual(
    rankingWindow(ranked, 'near', '29').entries.map((e) => e.rank),
    [24, 25, 26, 27, 28, 29, 30]
  )
})
test('top ten keeps the own rank available even outside the list and all is unfiltered', () => {
  const view = rankingWindow(ranked, 'top', '18')
  assert.equal(view.entries.length, 10)
  assert.equal(view.ownRank, 18)
  assert.equal(
    view.entries.some((e) => e.row.id === '18'),
    false
  )
  assert.equal(rankingWindow(ranked, 'all', '18').entries.length, 30)
})
test('missing identity falls back to top ten; small and empty rankings remain safe', () => {
  const view = rankingWindow(ranked, 'near', 'missing')
  assert.equal(view.fallback, true)
  assert.equal(view.ownRank, null)
  assert.equal(view.entries.length, 10)
  assert.equal(rankingWindow(ranked.slice(0, 3), 'top', '1').entries.length, 3)
  assert.deepEqual(rankingWindow([], 'near').entries, [])
})
