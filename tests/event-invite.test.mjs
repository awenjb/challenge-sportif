import {test} from 'node:test'
import assert from 'node:assert/strict'
import {eventInvitation,eventLink,clearEventLink,validEventCode} from '../src/event-invite.mjs'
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
