import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import {
  recapSharePalette,
  recapShareLayout,
  recapShareNumber,
  recapShareRank,
  recapShareFavorite,
  recapShareMedals,
  recapShareLines,
  recapShareFilename
} from '../src/recap-share-utils.mjs'

test('square and story export use exact pixel dimensions and non-overlapping sections', () => {
  for (const format of ['square', 'story']) {
    const l = recapShareLayout(format)
    assert.equal(l.width, 1080)
    assert.equal(l.height, format === 'story' ? 1920 : 1080)
    assert.ok(
      l.name < l.hero &&
        l.hero + l.heroH < l.metrics &&
        l.metrics + l.metricH * 2 + 16 <= l.favorite
    )
    assert.ok(
      l.favorite + l.favoriteH < l.medals &&
        l.medals + l.medalH < l.footer - 34 &&
        l.footer + 42 < l.height
    )
    assert.equal(l.medalRows, format === 'story' ? 2 : 1)
  }
})
test('medals are earned, unique, bounded by format and optionally selected', () => {
  const medals = Array.from({ length: 10 }, (_, i) => ({
    id: String(i),
    label: 'Succès ' + i,
    icon: 'star:gold',
    scope: 'personal'
  }))
  assert.deepEqual(recapShareMedals([], 'square'), {
    visible: [],
    remaining: 0,
    limit: 4,
    total: 0
  })
  assert.equal(recapShareMedals(medals, 'story').visible.length, 8)
  const square = recapShareMedals([...medals, medals[0]], 'square')
  assert.equal(square.visible.length, 4)
  assert.equal(square.remaining, 6)
  assert.deepEqual(
    recapShareMedals(medals, 'square', ['9', '5', 'fake']).visible.map((m) => m.id),
    ['5', '9']
  )
  assert.equal(recapShareMedals(medals, 'story', []).remaining, 10)
})
test('event palette stays independent of temporary interface themes', () => {
  assert.deepEqual(recapSharePalette('unknown'), recapSharePalette('original'))
  assert.notDeepEqual(recapSharePalette('rowing'), recapSharePalette('forest'))
  assert.notDeepEqual(recapSharePalette('christmas'), recapSharePalette('halloween'))
})
test('empty activity and rank data are handled without fabricated results', () => {
  assert.equal(recapShareNumber(0), '0')
  assert.equal(recapShareRank(null, 20), '')
  assert.equal(recapShareRank(1, 1), '1er sur 1 participant')
  assert.equal(recapShareRank(2, 20), '2e sur 20 participants')
  assert.equal(recapShareFavorite([]), null)
  const sports = [
    { label: 'Course', points: 30, activities: 2 },
    { label: 'Vélo', points: 50, activities: 1 },
    { label: 'Aviron', points: 100, activities: 0 }
  ]
  assert.equal(recapShareFavorite(sports).label, 'Vélo')
  assert.equal(sports[0].label, 'Course')
})
test('long names and safe export filenames', () => {
  const title = recapShareLines(
    'Challenge multisport de la communauté universitaire de Montréal',
    24,
    2
  )
  assert.equal(title.length, 2)
  assert.ok(title.every((s) => Array.from(s).length <= 24))
  assert.ok(title[1].endsWith('…'))
  assert.deepEqual(recapShareLines('🚣 Aviron', 31, 2), ['🚣 Aviron'])
  assert.equal(
    recapShareFilename('Été à Montréal / 2026', 'story'),
    'zechallenge-bilan-ete-a-montreal-2026-story.png'
  )
})
test('share is available for final recaps only and excludes a hidden name or rank from the SVG', () => {
  const recap = readFileSync(new URL('../src/SportRecap.tsx', import.meta.url), 'utf8'),
    share = readFileSync(new URL('../src/ShareableRecap.tsx', import.meta.url), 'utf8')
  assert.match(recap, /\{final\s*&&\s*\(\s*<ShareableRecap/)
  assert.match(share, /name=\{showName\s*\?\s*name\.trim\(\)\s*:\s*''\}/)
  assert.match(share, /rank\s*=\s*showRank\s*\?\s*recapShareRank/)
  assert.match(share, /recapShareMedals\(data\.medals,\s*format,\s*selectedIds\)/)
  assert.match(share, /<MedalSymbol icon=\{medal\.icon\}/)
  assert.match(share, /XMLSerializer/)
  assert.match(share, /canvas\.toBlob/)
  assert.doesNotMatch(share, /\.rpc\(|\.storage\.|fetch\(/)
})
