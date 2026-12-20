import test from 'node:test'
import assert from 'node:assert/strict'
import { buildWorkbook, openZip, zipStore } from '../src/program-xlsx.mjs'
import { programColumns } from '../src/program-utils.mjs'

test('XLSX exports a real OOXML workbook with escaped text, numeric cells, and no formulas', async () => {
  const bytes = buildWorkbook([
    { name: 'Programme', rows: [programColumns, ['2026-12-20', '', '=1+2 & <sport>', 'Vélo', 60]] }
  ])
  const archive = openZip(bytes)
  assert.ok(archive.has('[Content_Types].xml'))
  assert.match(await archive.read('xl/workbook.xml'), /name="Programme"/)
  const sheet = await archive.read('xl/worksheets/sheet1.xml')
  assert.match(sheet, /=1\+2 &amp; &lt;sport&gt;/)
  assert.match(sheet, /<v>60<\/v>/)
  assert.doesNotMatch(sheet, /<f[ >]/)
})
test('zip reads space and accented text and refuses corrupted data', async () => {
  const bytes = zipStore({ 'test.xml': 'Séance & vélo' })
  assert.equal(await openZip(bytes).read('test.xml'), 'Séance & vélo')
  bytes[38] ^= 1
  await assert.rejects(openZip(bytes).read('test.xml'), /corrompu/)
  assert.throws(() => openZip(new Uint8Array(12)), /vide|volumineux/)
})

test('zip rejects malformed central-directory metadata', () => {
  const bytes = zipStore({ 'test.xml': 'sample' })
  const data = new DataView(bytes.buffer)
  const end = bytes.length - 22
  data.setUint16(end + 8, 0, true)
  assert.throws(() => openZip(bytes), /invalide/)
  data.setUint16(end + 8, 1, true)
  data.setUint32(end + 12, data.getUint32(end + 12, true) - 1, true)
  assert.throws(() => openZip(bytes), /Structure ZIP/)
})
