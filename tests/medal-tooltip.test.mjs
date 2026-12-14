import { css } from './read-styles.mjs'
import test from 'node:test'
import assert from 'node:assert/strict'
import { medalTooltipPosition } from '../src/medal-tooltip.mjs'
import { readFileSync } from 'node:fs'
const view = { width: 800, height: 600 },
  size = { width: 260, height: 150 }
test('last-row medal opens above rather than being clipped', () => {
  assert.deepEqual(
    medalTooltipPosition({ left: 640, top: 500, bottom: 540, width: 60 }, size, view),
    { left: 532, top: 344 }
  )
})
test('first row opens below; horizontal edges and small viewport are clamped', () => {
  assert.deepEqual(medalTooltipPosition({ left: 0, top: 12, bottom: 40, width: 60 }, size, view), {
    left: 8,
    top: 46
  })
  assert.deepEqual(
    medalTooltipPosition(
      { left: 80, top: 80, bottom: 110, width: 60 },
      { width: 500, height: 500 },
      { width: 200, height: 200 }
    ),
    { left: 8, top: 8 }
  )
})
test('tooltip is portaled outside the collapsed clipping container and keeps event identity', () => {
  const ui = readFileSync(new URL('../src/RecentSuccesses.tsx', import.meta.url), 'utf8')
  assert.match(ui, /createPortal\(\s*<div\s+ref=\{tip\}/)
  assert.match(ui, /active\.anchor\.closest\('\.event-app'\)/)
  assert.match(ui, /onPointerEnter/)
  assert.match(ui, /onFocus/)
  assert.match(ui, /onClick/)
  assert.match(ui, /aria-describedby/)
  assert.match(css, /\.medal-tooltip-floating\{position:fixed/)
  assert.doesNotMatch(css, /\.medal-tooltip\{position:absolute/)
})
