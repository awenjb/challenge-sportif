import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { css } from './read-styles.mjs'

const read = (file) => readFileSync(new URL('../src/' + file, import.meta.url), 'utf8')
const home = read('main.tsx')
const portal = read('EventPortal.tsx')
const themes = read('styles/themes-et-styles.css')

test('the public homepage uses a single layout wrapper and consistent card action structure', () => {
  assert.match(home, /className="home-page"/)
  assert.match(
    portal,
    /className="event-card-kind-row"[\s\S]*?className=\{'status-chip event-status /
  )
  assert.match(portal, /className="event-card-meta"/)
  assert.match(portal, /className="event-card-actions"/)
  assert.match(
    css,
    /\.home-page \.portal-section,[^\n]*\{[^}]*margin:0;[^}]*padding:var\(--home-padding\)/
  )
  assert.match(css, /\.home-page \.event-card-actions\{[^}]*margin-top:auto/)
})

test('portal cards use a consistent two-column desktop grid even if the category has only one event', () => {
  assert.match(
    css,
    /\.home-page \.portal-kind-groups\{[^}]*grid-template-columns:repeat\(2,minmax\(0,1fr\)\)/
  )
  assert.match(css, /\.home-page \.portal-kind-group:only-child\{grid-column:1\/-1/)
  assert.match(
    css,
    /\.home-page \.portal-kind-group:only-child \.event-card-grid\{grid-template-columns:repeat\(2,minmax\(0,1fr\)\)/
  )
  assert.match(
    css,
    /@media \(max-width: 720px\)\{[^\n]*?\.home-page \.portal-kind-group:only-child \.event-card-grid\{grid-template-columns:minmax\(0,1fr\)/
  )
  assert.match(portal, /data-balanced=\{groups.length === 2 && groups.every/)
})

test('edition visual styles do not change homepage card geometry; the event accent is retained', () => {
  for (const style of ['signature', 'chrono', 'journal']) {
    assert.ok(!themes.includes('[data-event-style="' + style + '"].event-portal-card'))
    assert.ok(themes.includes('.event-app[data-event-style="' + style + '"]'))
  }
  assert.match(
    css,
    /\.home-page \.event-portal-card\{[^}]*border-top:3px solid var\(--event-bg,var\(--brand\)\);[^}]*border-radius:var\(--home-card-radius\)/
  )
  assert.match(css, /:root\[data-theme="dark"\] \.home-page \.event-portal-card/)
  assert.match(css, /\.home-page \.event-portal-card:is\([^)]*\)::before\{[^}]*position:absolute/)
})
