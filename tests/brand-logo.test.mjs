import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8')
test('the Ze outline monogram is identical in header, auth and favicon; sport bolt is unchanged',()=>{
 const ui=read('src/ui.tsx'),main=read('src/main.tsx'),icon=read('public/favicon.svg')
 const mark=ui.match(/export function BrandBolt[^\n]*<path d="([^"]+)"/)?.[1]
 assert.ok(mark)
 assert.ok(mark.includes('C')&&mark.includes('25.9 9.6'))
 assert.ok(icon.includes('d="'+mark+'"'))
 assert.ok(ui.includes('stroke="currentColor"'))
 assert.ok(ui.includes('bolt:<path d="m13 2-9 12h7l-1 8 10-12h-7z"'))
 assert.ok(ui.includes('className="brand-mark"><BrandBolt/>'))
 assert.ok(main.includes('className="auth-kicker"><BrandBolt size={18}/>'))
 assert.ok(read('index.html').includes('%BASE_URL%favicon.svg'))
 assert.ok(ui.includes('{paths[name]}</svg>'))
})
