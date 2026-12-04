import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const feed=readFileSync(new URL('../src/ActivityFeed.tsx',import.meta.url),'utf8')
test('event homepage opens the paginated full feed with all entries selected by default',()=>{
 assert.match(feed,/\[expanded,Expand\]=useState\(true\),\[filter,Filter\]=useState\('all'\)/)
 assert.match(feed,/p_filter:filter,[^\n]*p_limit:12/)
 assert.match(feed,/if\(!expanded\)\{request\.current\?\.abort\(\);Pending\(false\);Fault\(''\);return\}/)
 assert.match(feed,/onClick=\{\(\)=>Expand\(v=>!v\)\}/)
 assert.ok(feed.includes("expanded?'Vue rapide':'Toute l’actualité'"))
 assert.ok(feed.includes('Voir plus d’actualités'))
})
