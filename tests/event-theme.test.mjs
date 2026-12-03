import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const css=readFileSync(new URL('../src/style.css',import.meta.url),'utf8')
const main=readFileSync(new URL('../src/main.tsx',import.meta.url),'utf8')
const portal=readFileSync(new URL('../src/EventPortal.tsx',import.meta.url),'utf8')
const themes=['forest','ocean','volcano','aurora','eclipse','boreal']
const luminance=hex=>{let s=hex.slice(1);if(s.length===3)s=[...s].map(x=>x+x).join('');return [0,2,4].map(i=>parseInt(s.slice(i,i+2),16)/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4).reduce((sum,x,i)=>sum+x*[.2126,.7152,.0722][i],0)}
const contrast=(a,b)=>{let x=luminance(a),y=luminance(b);return (Math.max(x,y)+.05)/(Math.min(x,y)+.05)}
const val=(body,key)=>body.match(new RegExp('--'+key+':(#[0-9a-f]+)'))?.[1]
test('all event themes support contrasting text in light and dark mode',()=>{for(const theme of themes){const sel='.event-theme-scope[data-event-theme="'+theme+'"]';const light=css.split(sel+'{')[1].split('}')[0];const dark=css.split(':root[data-theme=dark] '+sel+'{')[1].split('}')[0];for(const [mode,body,surface] of [['light',light,'#fffefa'],['dark',dark,'#172838']]){const brand=val(body,'brand');assert.ok(contrast(brand,val(body,'brand-ink'))>=4.5,theme+' '+mode+' button');assert.ok(contrast(brand,val(body,'brand-soft'))>=4.5,theme+' '+mode+' selected');assert.ok(contrast(brand,surface)>=4.5,theme+' '+mode+' text');assert.ok(contrast(brand,val(body,'event-page-bg'))>=4.5,theme+' '+mode+' page');}assert.ok(contrast(val(light,'hero-muted'),val(light,'hero'))>=4.5,theme+' hero');assert.ok(contrast(val(light,'hero-muted'),val(light,'hero-end'))>=4.5,theme+' hero gradient end')}})
test('event theme is scoped and semantic colors are kept',()=>{assert.match(main,/page==='challenge'&&session&&!flow&&!recovery&&challenge\?'event-app event-theme-scope'/);assert.match(main,/challenge\?\.motto\?\.trim\(\)/);assert.match(portal,/event-portal-card event-theme-scope/);assert.match(css,/\.recap-split-track \.week-sport,\.progress-fill,\.progress-fill\.complete\)\{background:var\(--sport-color\)\}/);assert.match(css,/\.recap-split-track \.week-bonus\)\{background:var\(--sun\)\}/)})
