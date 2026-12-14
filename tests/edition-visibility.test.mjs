import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  visibleEditions,
  showEditionStatus,
  editionOptionLabel
} from '../src/edition-visibility.mjs'
const rows = [
  { name: 'Projet', status: 'draft' },
  { name: 'Décembre', status: 'published' },
  { name: 'Novembre', status: 'closed' },
  { name: 'Ancien', status: 'closed', archived: true }
]
test('participants never see draft editions, admins see all', () => {
  assert.deepEqual(visibleEditions(rows, false), rows.slice(1))
  assert.deepEqual(visibleEditions(rows, true), rows)
})
test('publication status is hidden for participants in selector and banner', () => {
  assert.equal(editionOptionLabel(rows[1], false), 'Décembre')
  assert.equal(showEditionStatus(rows[1], false), false)
  assert.equal(editionOptionLabel(rows[1], true), 'Décembre (Publié)')
  assert.equal(showEditionStatus(rows[1], true), true)
  assert.equal(editionOptionLabel(rows[2], false), 'Novembre')
  assert.equal(showEditionStatus(rows[2], false), false)
  assert.equal(editionOptionLabel(rows[2], true), 'Novembre (Clôturé)')
  assert.equal(editionOptionLabel(rows[3], false), 'Ancien')
  assert.equal(showEditionStatus(rows[3], false), false)
  assert.equal(editionOptionLabel(rows[3], true), 'Ancien (Archivé)')
})
