import { css } from './read-styles.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const main = readFileSync(new URL('../src/main.tsx', import.meta.url), 'utf8')
const portal = readFileSync(new URL('../src/EventPortal.tsx', import.meta.url), 'utf8')
const themes = [
  'original',
  'halloween',
  'christmas',
  'forest',
  'ocean',
  'volcano',
  'aurora',
  'eclipse',
  'boreal',
  'signature',
  'rowing'
]
const luminance = (hex) => {
  let s = hex.slice(1)
  if (s.length === 3) s = [...s].map((x) => x + x).join('')
  return [0, 2, 4]
    .map((i) => parseInt(s.slice(i, i + 2), 16) / 255)
    .map((x) => (x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4))
    .reduce((sum, x, i) => sum + x * [0.2126, 0.7152, 0.0722][i], 0)
}
const contrast = (a, b) => {
  let x = luminance(a),
    y = luminance(b)
  return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05)
}
const val = (body, key) => {
  const v = body.match(new RegExp('--' + key + ':(#[0-9a-f]+)'))?.[1]
  assert.ok(v, 'Missing colour ' + key + ' in ' + body)
  return v
}
// Match the complete selector, not a suffix of a more specific decoration rule.
const paletteRule = (selector) => {
  const prefix = selector + '{--brand:'
  const rule = css.split('\n').find((line) => line.trimStart().startsWith(prefix))
  assert.ok(rule, 'Missing palette ' + selector)
  return rule.split('}')[0]
}
test('all event themes support contrasting text in light and dark mode', () => {
  for (const theme of themes) {
    const sel = '.event-theme-scope[data-event-theme="' + theme + '"]'
    const light = paletteRule(sel)
    const dark = paletteRule(':root[data-theme="dark"] ' + sel)
    for (const [mode, body, surface] of [
      ['light', light, '#fffefa'],
      ['dark', dark, '#172838']
    ]) {
      const brand = val(body, 'brand')
      assert.ok(contrast(brand, val(body, 'brand-ink')) >= 4.5, theme + ' ' + mode + ' button')
      assert.ok(contrast(brand, val(body, 'brand-soft')) >= 4.5, theme + ' ' + mode + ' selected')
      assert.ok(contrast(brand, surface) >= 4.5, theme + ' ' + mode + ' text')
      assert.ok(contrast(brand, val(body, 'event-page-bg')) >= 4.5, theme + ' ' + mode + ' page')
    }
    assert.ok(contrast(val(light, 'hero-muted'), val(light, 'hero')) >= 4.5, theme + ' hero')
    assert.ok(
      contrast(val(light, 'hero-muted'), val(light, 'hero-end')) >= 4.5,
      theme + ' hero gradient end'
    )
  }
})
test('event theme is scoped and semantic colors are kept', () => {
  assert.match(
    main,
    /\(page\s*===\s*'challenge'\s*&&\s*session\s*&&\s*!flow\s*&&\s*!recovery\s*&&\s*challenge\)\s*\|\|\s*seasonalPalette\s*\?\s*'event-app event-theme-scope'/
  )
  assert.match(main, /challenge\?\.motto\?\.trim\(\)/)
  assert.match(portal, /event-portal-card event-theme-scope/)
  assert.match(
    css,
    /\.recap-split-track \.week-sport,\.progress-fill,\.progress-fill\.complete\)\{background:var\(--sport-color\)\}/
  )
  assert.match(css, /\.recap-split-track \.week-bonus\)\{background:var\(--sun\)\}/)
})

test('original identity retains the original colours and is the default', () => {
  const root = css.split(':root{')[1].split('}')[0]
  const original = css.split('.event-theme-scope[data-event-theme="original"]{')[1].split('}')[0]
  for (const key of [
    'brand',
    'brand-ink',
    'brand-soft',
    'surface-2',
    'line',
    'hero',
    'hero-end',
    'hero-muted'
  ])
    assert.equal(val(original, key), val(root, key), key)
  assert.equal(val(original, 'event-page-bg'), val(root, 'bg'))
  assert.match(main, /effectiveEventTheme\(challenge\.visual_theme,\s*calendarDate\)/)
  assert.match(portal, /effectiveEventTheme\(e\.visual_theme,\s*now\)/)
  const sql = readFileSync(
    new URL('../supabase/migrations/077_event_templates.sql', import.meta.url),
    'utf8'
  )
  assert.match(sql, /visual_theme text not null default 'original'/)
  const wizard = readFileSync(new URL('../src/EventTemplates.tsx', import.meta.url), 'utf8')
  for (const theme of themes) {
    assert.ok(wizard.includes("['" + theme + "',"), theme)
    assert.ok(
      readFileSync(
        new URL('../supabase/migrations/079_rowing_theme.sql', import.meta.url),
        'utf8'
      ).includes("'" + theme + "'"),
      theme
    )
  }
})

test('interface styles are independent from the palette and default to standard', () => {
  const sql = readFileSync(
    new URL('../supabase/migrations/077_event_templates.sql', import.meta.url),
    'utf8'
  )
  const editor = readFileSync(new URL('../src/EventTemplates.tsx', import.meta.url), 'utf8')
  const design = readFileSync(new URL('../src/EventDesign.tsx', import.meta.url), 'utf8')
  assert.match(sql, /visual_style text not null default 'standard'/)
  assert.match(main, /challenge\.visual_style\s*\?\?\s*'standard'/)
  assert.match(editor, /p_theme:\s*theme,\s*p_style:\s*style/)
  for (const s of ['signature', 'chrono', 'journal']) {
    assert.match(design, new RegExp("\\[\\s*'" + s + "'"))
    assert.ok(css.includes('.event-app[data-event-style="' + s + '"]'))
    assert.ok(sql.includes("'" + s + "'"))
  }
  assert.match(portal, /data-event-style=\{e\.visual_style\s*\?\?\s*'standard'\}/)
})

test('Signature is a style selector label, not a participant banner', () => {
  const design = readFileSync(new URL('../src/EventDesign.tsx', import.meta.url), 'utf8')
  assert.match(design, /style\s*===\s*'signature'\s*\?\s*'Progression du challenge'/)
  assert.match(css, /\.event-app\[data-event-style="signature"\]\{--radius:12px/)
  assert.match(
    css,
    /\.event-app\[data-event-style="signature"\] \.team-avatar\{border-radius:50%\}/
  )
})

test('Chrono uses race-board layout and real ranking gaps', () => {
  assert.match(main, /competition=\{challenge\?\.visual_style\s*===\s*'chrono'\}/)
  assert.match(
    css,
    /\.event-app\[data-event-style="chrono"\] \.metric-week\{grid-column:1\/-1;grid-row:1/
  )
  const ui = readFileSync(new URL('../src/ui.tsx', import.meta.url), 'utf8')
  assert.match(ui, /competition\s*\?\s*rankingGaps\(sorted,\s*ownId,\s*mode\)\s*:\s*null/)
})

test('Carnet presents the notebook treatment without changing scoring', () => {
  const design = readFileSync(new URL('../src/EventDesign.tsx', import.meta.url), 'utf8')
  assert.match(design, /style\s*===\s*'journal'\s*\?\s*'Mon calendrier'/)
  assert.match(css, /--journal-writing:/)
  assert.match(
    css,
    /\.event-app\[data-event-style="journal"\] \.event-style-day-track\{display:grid/
  )
  assert.match(main, /challenge\.visual_style\s*===\s*'journal'\s*\?\s*'Mon journal de séances'/)
  assert.match(
    css,
    /\.event-app\[data-event-style="journal"\] \.score-card \.hero-action\{background:var\(--brand\);color:var\(--brand-ink\)\}/
  )
})

test('advanced accents follow each palette with sufficient contrast', () => {
  assert.match(css, /--design-accent:var\(--event-accent,var\(--sun\)\)/)
  for (const t of themes) {
    const v = css.match(
      new RegExp(
        '\\[data-event-theme="' + t + '"\\]\\{--event-bg:(#[0-9a-f]+);--event-accent:(#[0-9a-f]+)'
      )
    )
    assert.ok(v, t)
    assert.ok(contrast(v[2], '#162a3b') >= 4.5, t + ' active nav')
    assert.ok(contrast(v[2], v[1]) >= 4.5, t + ' hero accent')
  }
})
