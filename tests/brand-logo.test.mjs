import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8')
test('brand bolt keeps the original outline and rotates only the brand by 25 degrees',()=>{const ui=read('src/ui.tsx'),main=read('src/main.tsx'),icon=read('public/favicon.svg');const path='m13 2-9 12h7l-1 8 10-12h-7z';assert.ok(ui.includes('bolt:<path d="'+path+'"'));assert.ok(icon.includes('d="'+path+'"'));assert.ok(ui.includes('<g transform="rotate(25 12 12)">{paths.bolt}</g>'));assert.ok(ui.includes('className="brand-mark"><BrandBolt/>'));assert.ok(main.includes('className="auth-kicker"><BrandBolt size={18}/>'));assert.ok(icon.includes('rotate(25 12 12)'));assert.ok(read('index.html').includes('%BASE_URL%favicon.svg'));assert.ok(ui.includes('{paths[name]}</svg>'))})
