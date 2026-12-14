import { css } from './read-styles.mjs'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const rules = css.slice(css.indexOf('/* Halloween équilibré'), css.indexOf('/* Aviron :'))
test('Halloween decorations are local, lightweight and scoped to the palette', () => {
  for (const asset of ['moon-bats', 'web-stars', 'pumpkin', 'night', 'ghost', 'twilight']) {
    const svg = readFileSync(new URL('../src/halloween/' + asset + '.svg', import.meta.url), 'utf8')
    assert.match(svg, /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" viewBox=/)
    assert.ok(Buffer.byteLength(svg) < 4096)
    assert.doesNotMatch(svg, /<(?:script|foreignObject|image)\b|\bhref=/)
    assert.ok(rules.includes('../halloween/' + asset + '.svg'))
  }
  const selectors = [...rules.matchAll(/([^{}]+)\{/g)]
    .map((m) => m[1].trim())
    .filter((s) => !s.startsWith('@'))
  assert.ok(selectors.length > 10)
  for (const selector of selectors)
    for (const part of selector.split(','))
      assert.ok(part.includes('[data-event-theme="halloween"]'), part)
  assert.doesNotMatch(rules, /animation\s*:/)
})
test('Halloween preview preserves the four styles including journal grid', () => {
  assert.match(
    rules,
    /data-event-style="journal"[^{}]*\{\s*background-image:url\("\.\.\/halloween\/twilight\.svg"\),linear-gradient/
  )
  assert.match(rules, /data-theme="dark"[^{}]*data-event-theme="halloween"/)
  const preview = readFileSync(new URL('../src/EventTemplates.tsx', import.meta.url), 'utf8')
  assert.match(preview, /theme\s*===\s*'halloween'\s*&&\s*\(\s*<div className=\"featured-event\"/)
})
