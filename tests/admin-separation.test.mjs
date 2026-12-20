import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { css } from './read-styles.mjs'
import { administrationAccess, managedEditionId } from '../src/admin-utils.mjs'

const editions = [{ id: 'public' }, { id: 'draft' }, { id: 'private' }]
const access = (options = {}) =>
  administrationAccess({ active: true, isAdmin: false, managedIds: [], editions, ...options })

test('site administrators can access both spaces, including before any event exists', () => {
  assert.deepEqual(access({ isAdmin: true }), { siteAdmin: true, eventAdmin: true, editions })
  assert.deepEqual(access({ isAdmin: true, editions: [] }), {
    siteAdmin: true,
    eventAdmin: true,
    editions: []
  })
})

test('moderators can only select their assigned editions, including private events and drafts', () => {
  assert.deepEqual(access({ managedIds: ['draft', 'private', 'removed'] }), {
    siteAdmin: false,
    eventAdmin: true,
    editions: [editions[1], editions[2]]
  })
})

test('participants, suspended accounts and a session without loaded context have no management access', () => {
  const none = { siteAdmin: false, eventAdmin: false, editions: [] }
  assert.deepEqual(access(), none)
  assert.deepEqual(access({ active: false, isAdmin: true, managedIds: ['private'] }), none)
  assert.deepEqual(access({ managedIds: ['removed'] }), none)
})

test('managed edition selection falls back only to a currently authorized edition', () => {
  assert.equal(managedEditionId(editions, 'private'), 'private')
  assert.equal(managedEditionId([editions[1]], 'private'), 'draft')
  assert.equal(managedEditionId([], 'private'), '')
})

const src = (file) => readFileSync(new URL('../src/' + file, import.meta.url), 'utf8')

test('site and event panels use distinct operations and navigation', () => {
  const site = src('SiteAdminPanel.tsx'),
    event = src('AdminPanel.tsx')
  assert.match(site, /admin_accounts/)
  assert.match(site, /admin_audit_recent/)
  assert.doesNotMatch(
    site,
    /challenge_id|EventTemplateWizard|ModeratorPanel|admin_set_moderator_events/
  )
  assert.match(event, /EventTemplateWizard/)
  assert.match(event, /ModeratorPanel/)
  assert.match(event, /EventAudit/)
  assert.doesNotMatch(event, /admin_accounts|admin_audit_recent|HomeEditor|PrivacyAdmin|set_role/)
  assert.doesNotMatch(
    src('ui.tsx').split('export function MainNav')[1].split('export function Status')[0],
    /Administration/
  )
})

test('the app mounts independent pages guarded by their access and uses a separate event selection', () => {
  const app = src('main.tsx')
  assert.match(app, /page === 'site-admin' && siteAdmin \? \(/)
  assert.match(app, /page === 'event-admin' && eventAdmin \? \(/)
  assert.match(app, /cid=\{managedId\}/)
  assert.match(app, /onChange=\{\(e\) => setEventAdminId\(e.target.value\)\}/)
  assert.match(app, /!managementPage && \(\s*<label className="edition-picker header-edition"/)
})

test('event creation is a separate action reserved for site administrators', () => {
  const panel = src('AdminPanel.tsx')
  const toolbar = panel.split('<div className="event-admin-toolbar">')[1].split('{error && (')[0]
  const navigation = toolbar.split('</nav>')[0]
  assert.doesNotMatch(navigation, /Créer un événement/)
  assert.match(toolbar, /\{globalAdmin && \(\s*<div className="event-admin-create">/)
  assert.match(toolbar, /onClick=\{\(\) => openTab\('Créer un événement'\)\}/)
  assert.match(toolbar, /aria-current=\{tab === 'Créer un événement' \? 'page' : undefined\}/)
  assert.match(css, /\.event-admin-toolbar\{[^}]*gap:20px/)
  assert.match(
    css,
    /\.event-admin-toolbar>\.admin-nav \+ \.event-admin-create\{[^}]*border-inline-start:1px solid var\(--line\)/
  )
  assert.match(css, /@media \(max-width: 760px\)\{\.event-admin-toolbar\{flex-direction:column/)
})
