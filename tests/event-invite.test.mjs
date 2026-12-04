import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {eventInvitation,eventLink,clearEventLink,validEventCode,enrolledEventId} from '../src/event-invite.mjs'
test('public and private event links keep the GitHub Pages path and remove obsolete invitation parameters',()=>{
 const url='https://example.test/challenge-sportif/?team=old#auth'
 const event='00000000-0000-0000-0000-000000000001',code='abcdef0123456789abcdef0123456789'
 assert.deepEqual(eventInvitation(eventLink(url,event,null)),{event,code:null})
 assert.deepEqual(eventInvitation(eventLink(url,event,code)),{event,code})
 assert.deepEqual(eventInvitation(eventLink(url,null,code)),{event:null,code})
 assert.equal(clearEventLink(eventLink(url,event,code)),'https://example.test/challenge-sportif/')
 assert.equal(eventInvitation(url),null)
 assert.equal(validEventCode('bad'),false)
 assert.equal(validEventCode(' '+code.toUpperCase()+' '),true)
})

test('an existing participant opens the requested event, not the first membership',()=>{
 const editions=[{id:'one',enrolled:true},{id:'two',enrolled:true},{id:'three',enrolled:false}]
 assert.equal(enrolledEventId({event:'TWO',code:null},editions,'u','u'),'two')
 assert.equal(enrolledEventId({event:'one',code:'old'},editions,'u','u'),'one')
 assert.equal(enrolledEventId({event:'three',code:null},editions,'u','u'),null)
 assert.equal(enrolledEventId({event:'missing',code:null},editions,'u','u'),null)
 assert.equal(enrolledEventId({event:null,code:'code'},editions,'u','u'),null)
 assert.equal(enrolledEventId({event:'two',code:null},editions,'other','u'),null)
 assert.equal(enrolledEventId({event:'two',code:null},editions,'u',undefined),null)
 assert.equal(enrolledEventId({event:'two',code:null},editions,'u','u',true),null)
})

test('login uses the current membership before showing the invitation and preview members skip acceptance',()=>{
 const main=readFileSync(new URL('../src/main.tsx',import.meta.url),'utf8')
 const portal=readFileSync(new URL('../src/EventPortal.tsx',import.meta.url),'utf8')
 assert.match(main,/if\(flow!=='event'\|\|!knownEventId\|\|contextError\)return/)
 assert.match(main,/dismissEvent\(\);SC\(knownEventId\);Tab\('Accueil'\);Page\('challenge'\)/)
 assert.match(main,/contextError\|\|contextOwner!==session.user.id\|\|knownEventId/)
 assert.match(portal,/if\(preview.enrolled\)\{await onExisting\(preview.id,c.signal\);return\}D\(preview\)/)
})
