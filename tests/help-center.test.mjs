import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const read = (name) => readFileSync(new URL('../src/' + name, import.meta.url), 'utf8')
test('the FAQ is public, contains both audiences and has no assistance action', () => {
  const help = read('HelpCenter.tsx'),
    app = read('main.tsx')
  assert.match(help, /Participants/)
  assert.match(help, /Organisateurs/)
  assert.doesNotMatch(help, /contacter l.assistance|mailto:|contact form|tickets|\.\/supabase/i)
  assert.match(app, /page\s*===\s*'help'\s*\?\s*\(\s*<HelpCenter/)
  assert.match(app, /onClick=\{openHelp\}>\s*Aide\s*<\/button>/)
})
test('the regulation viewer and editor are available in their intended places', () => {
  const app = read('main.tsx'),
    editor = read('AdminPanel.tsx'),
    portal = read('EventPortal.tsx')
  assert.match(
    app,
    /Barèmes de l’édition\s*<\/h2>\s*\{challenge\.has_regulation\s*&&\s*\(\s*<EventRegulation/
  )
  assert.match(
    app,
    /challenge\.description\?\.trim\(\)[\s\S]*?challenge\.has_regulation[\s\S]*?<EventRegulation/
  )
  assert.match(editor, /<EventRegulationEditor/)
  assert.match(portal, /e\.has_regulation[\s\S]*?<EventRegulation/)
  assert.match(portal, /data\.has_regulation\s*&&\s*\(\s*<EventRegulation/)
})
