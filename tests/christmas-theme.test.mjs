import { css } from './read-styles.mjs'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const rules = css.slice(css.indexOf('/* Noël équilibré'), css.indexOf('/* Halloween équilibré'))
test('Christmas decorations are local, lightweight and scoped to the palette', () => {
  for (const asset of ['sprig', 'garland', 'tree', 'forest', 'gift', 'snow']) {
    const svg = readFileSync(new URL('../src/christmas/' + asset + '.svg', import.meta.url), 'utf8')
    assert.match(svg, /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" viewBox=/)
    assert.ok(Buffer.byteLength(svg) < 4096)
    assert.doesNotMatch(svg, /<(?:script|foreignObject|image)\b|\bhref=/)
    assert.ok(rules.includes('../christmas/' + asset + '.svg'))
  }
  const selectors = [...rules.matchAll(/([^{}]+)\{/g)]
    .map((m) => m[1].trim())
    .filter((s) => !s.startsWith('@'))
  assert.ok(selectors.length > 10)
  for (const selector of selectors)
    for (const part of selector.split(','))
      assert.ok(part.includes('[data-event-theme="christmas"]'), part)
  assert.doesNotMatch(rules, /animation\s*:/)
})
test('Christmas preview preserves the four styles including journal grid', () => {
  assert.match(
    rules,
    /data-event-style="journal"[^{}]*\{\s*background-image:url\("\.\.\/christmas\/snow\.svg"\),linear-gradient/
  )
  assert.match(rules, /data-theme="dark"[^{}]*data-event-theme="christmas"/)
  const preview = readFileSync(new URL('../src/EventTemplates.tsx', import.meta.url), 'utf8')
  assert.match(preview, /theme\s*===\s*'christmas'\s*&&\s*\(\s*<div className=\"featured-event\"/)
})
