import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8')
test('the Ze outline monogram is identical in header, auth and favicon; sport bolt is unchanged', () => {
  const ui = read('src/ui.tsx'),
    main = read('src/main.tsx'),
    icon = read('public/favicon-ze.svg')
  const mark = ui.match(/export function BrandBolt[\s\S]*?<path d="([^"]+)"/)?.[1]
  assert.ok(mark)
  assert.ok(mark.includes('C') && mark.includes('25.9 9.6'))
  assert.ok(icon.includes('d="' + mark + '"'))
  assert.ok(ui.includes('stroke="currentColor"'))
  assert.ok(ui.includes('bolt: <path d="m13 2-9 12h7l-1 8 10-12h-7z"'))
  assert.match(ui, /className="brand-mark">\s*<BrandBolt\s*\/>/)
  assert.match(main, /className="auth-kicker">\s*<BrandBolt size=\{18\}\s*\/>/)
  assert.ok(read('index.html').includes('%BASE_URL%favicon-ze.svg'))
  assert.equal(read('public/favicon.svg'), icon)
  assert.ok(read('index.html').includes('%BASE_URL%favicon-ze-48.png'))
  const png = readFileSync(new URL('../public/favicon-ze-48.png', import.meta.url))
  assert.equal(png.subarray(0, 8).toString('hex'), '89504e470d0a1a0a')
  assert.equal(png.readUInt32BE(16), 48)
  assert.equal(png.readUInt32BE(20), 48)
  assert.match(ui, /\{paths\[name\]\}\s*<\/svg>/)
})
