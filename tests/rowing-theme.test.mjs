import { css } from './read-styles.mjs'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8')
test('rowing decorations are local and boats have exactly two non-crossing oars per rower', () => {
  const rowingStyles = css.split('/* Aviron :')[1]
  for (const asset of ['double', 'quad', 'waves', 'buoys', 'oars', 'medal', 'ripples', 'finish']) {
    const s = read('src/rowing/' + asset + '.svg')
    assert.ok(s.length < 9000)
    assert.doesNotMatch(s, /<(?:script|foreignObject|image|text)\b|\bhref=/)
    assert.ok(rowingStyles.includes('../rowing/' + asset + '.svg'))
  }
  for (const [asset, count] of [
    ['double', 2],
    ['quad', 4]
  ]) {
    const s = read('src/rowing/' + asset + '.svg')
    assert.equal([...s.matchAll(/data-rower="true"/g)].length, count)
    assert.equal([...s.matchAll(/data-oar="port" d="M-3 -4L-34 11"/g)].length, count)
    assert.equal([...s.matchAll(/data-oar="starboard" d="M3 -4L34 11"/g)].length, count)
  }
  assert.match(
    rowingStyles,
    /data-event-style="journal"[^{}]*\{\s*background-image:url\("\.\.\/rowing\/ripples\.svg"\),linear-gradient/
  )
  assert.match(rowingStyles, /data-theme="dark"[^{}]*data-event-theme="rowing"/)
  const preview = read('src/EventTemplates.tsx')
  assert.ok(preview.includes("['rowing', 'Aviron']"))
  assert.match(preview, /theme\s*===\s*'rowing'\s*&&\s*\(\s*<div className=\"featured-event\"/)
})
