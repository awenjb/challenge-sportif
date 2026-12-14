import { css } from './read-styles.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
test('all palettes share native UI typography without decorative font fallbacks', () => {
  assert.match(css, /--font-ui:system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif/)
  assert.match(css, /body\{[^{}]*font:16px\/1\.55 var\(--font-ui\)/)
  assert.doesNotMatch(
    css,
    /Comic Sans|Chalkboard|Segoe Print|Bradley Hand|font-family:[^{};]*\bcursive\b|@font-face|fonts\.googleapis/
  )
  const palettes = css.slice(css.indexOf('/* Noël équilibré'))
  assert.doesNotMatch(palettes, /font-family\s*:/)
})
test('Carnet uses readable upright titles and scores, with italics reserved for notes', () => {
  assert.match(css, /--journal-writing:var\(--font-ui\)/)
  assert.match(css, /journal"\] :is\(h1,h2\)\{font-family:var\(--font-ui\);[^}]*font-style:normal/)
  assert.match(
    css,
    /journal"\] :is\(\.score-value,\.metric-value,\.team-score\)\{font-family:var\(--font-ui\);[^}]*font-style:normal;font-variant-numeric:tabular-nums lining-nums/
  )
  assert.match(
    css,
    /journal"\] \.event-preview-metrics strong\{font-family:var\(--font-ui\);[^}]*font-style:normal/
  )
  assert.match(css, /\.journal-preview-note\{font-family:var\(--font-ui\);font-style:italic/)
})
test('Chrono reserves the alternate font for data, not ordinary labels or score units', () => {
  assert.match(css, /--chrono-mono:var\(--font-data\)/)
  assert.match(css, /chrono"\] \.event-style-header-line\{font-family:var\(--font-ui\)\}/)
  assert.match(
    css,
    /chrono"\] :is\(\.score-value,\.metric-value\)>span\{font-family:var\(--font-ui\)/
  )
  assert.match(css, /chrono"\] \.event-preview-metrics strong\{font-family:var\(--font-data\)/)
  assert.match(
    css,
    /\.ranking-table td\.rank-number,\.chrono-gap-board strong\)\{font-family:var\(--chrono-mono,monospace\)/
  )
})
