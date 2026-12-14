import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const feed = readFileSync(new URL('../src/ActivityFeed.tsx', import.meta.url), 'utf8')
test('event homepage opens the paginated full feed with all entries selected by default', () => {
  assert.match(
    feed,
    /\[expanded,\s*setExpanded\]\s*=\s*useState\(true\)[,\s]*(?:const\s+)?\[filter,\s*setFilter\]\s*=\s*useState\('all'\)/
  )
  assert.match(feed, /p_filter:\s*filter,[\s\S]*?p_limit:\s*12/)
  assert.match(
    feed,
    /if\s*\(!expanded\)\s*\{\s*request\.current\?\.abort\(\)\s*setPending\(false\)\s*setFault\(''\)\s*return\s*\}/
  )
  assert.match(feed, /onClick=\{\(\)\s*=>\s*setExpanded\(\(v\)\s*=>\s*!v\)\}/)
  assert.ok(feed.includes("expanded ? 'Vue rapide' : 'Toute l’actualité'"))
  assert.ok(feed.includes('Voir plus d’actualités'))
})
