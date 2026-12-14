import { test } from 'node:test'
import assert from 'node:assert/strict'
import { youtubeId, timelineSeries } from '../src/site-utils.mjs'
test('YouTube links validated, no arbitrary embeds', () => {
  assert.equal(youtubeId('https://youtu.be/abcdefghijk'), 'abcdefghijk')
  assert.equal(youtubeId('https://www.youtube.com/watch?v=abcdefghijk'), 'abcdefghijk')
  assert.equal(youtubeId(''), null)
  assert.throws(() => youtubeId('https://youtube.com.evil.test/watch?v=abcdefghijk'))
})
test('timeline fills missing days and zero members', () => {
  const t = {
    starts_on: '2026-11-01',
    ends_on: '2026-11-05',
    members: [
      {
        id: 'a',
        name: 'A',
        points: [
          { date: '2026-11-02', points: 10 },
          { date: '2026-11-04', points: 15 }
        ]
      },
      { id: 'b', name: 'B', points: [] }
    ]
  }
  const x = timelineSeries(t)
  assert.deepEqual(x.series[0].values, [0, 10, 10, 15, 15])
  assert.deepEqual(x.series[1].values, [0, 0, 0, 0, 0])
})
