// Minimal, local OOXML workbook codec for the program's tabular template.
// No network, macros, formula evaluation or external relationships. Limits
// protect the browser against oversized uploads and compressed ZIP bombs.
const encoder = new TextEncoder()
const decoder = new TextDecoder()
const MAX_FILE = 10 * 1024 * 1024
const MAX_XML = 20 * 1024 * 1024
const xmlNS = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
const relNS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
const packageNS = 'http://schemas.openxmlformats.org/package/2006/relationships'
const xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
const crcTable = Uint32Array.from({ length: 256 }, (_, n) => {
  for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1
  return n >>> 0
})
function crc32(bytes) {
  let n = 0xffffffff
  for (const byte of bytes) n = crcTable[(n ^ byte) & 255] ^ (n >>> 8)
  return (n ^ 0xffffffff) >>> 0
}
function concat(parts) {
  const output = new Uint8Array(parts.reduce((n, p) => n + p.length, 0))
  let offset = 0
  for (const p of parts) {
    output.set(p, offset)
    offset += p.length
  }
  return output
}
const view = (a) => new DataView(a.buffer, a.byteOffset, a.byteLength)

// Uncompressed ZIP output is supported by Excel and avoids a compression dependency.
export function zipStore(files) {
  const local = [],
    central = []
  let offset = 0
  for (const [path, content] of Object.entries(files)) {
    const name = encoder.encode(path),
      bytes = typeof content === 'string' ? encoder.encode(content) : content
    const crc = crc32(bytes),
      header = new Uint8Array(30),
      h = view(header)
    h.setUint32(0, 0x04034b50, true)
    h.setUint16(4, 20, true)
    h.setUint16(6, 0x800, true)
    h.setUint32(14, crc, true)
    h.setUint32(18, bytes.length, true)
    h.setUint32(22, bytes.length, true)
    h.setUint16(26, name.length, true)
    local.push(header, name, bytes)
    const directory = new Uint8Array(46),
      d = view(directory)
    d.setUint32(0, 0x02014b50, true)
    d.setUint16(4, 20, true)
    d.setUint16(6, 20, true)
    d.setUint16(8, 0x800, true)
    d.setUint32(16, crc, true)
    d.setUint32(20, bytes.length, true)
    d.setUint32(24, bytes.length, true)
    d.setUint16(28, name.length, true)
    d.setUint32(42, offset, true)
    central.push(directory, name)
    offset += header.length + name.length + bytes.length
  }
  const listing = concat(central),
    end = new Uint8Array(22),
    e = view(end)
  e.setUint32(0, 0x06054b50, true)
  e.setUint16(8, Object.keys(files).length, true)
  e.setUint16(10, Object.keys(files).length, true)
  e.setUint32(12, listing.length, true)
  e.setUint32(16, offset, true)
  return concat([...local, listing, end])
}

// Read only listed XML entries, supporting ZIP methods Store and Deflate.
export function openZip(input) {
  const bytes = input instanceof Uint8Array ? input : new Uint8Array(input),
    data = view(bytes)
  if (bytes.length > MAX_FILE || bytes.length < 22)
    throw Error('Fichier Excel vide ou trop volumineux (10 Mo maximum).')
  let end = -1
  for (let i = bytes.length - 22; i >= Math.max(0, bytes.length - 65557); i--) {
    if (
      data.getUint32(i, true) === 0x06054b50 &&
      i + 22 + data.getUint16(i + 20, true) === bytes.length
    ) {
      end = i
      break
    }
  }
  if (
    end < 0 ||
    data.getUint16(end + 4, true) ||
    data.getUint16(end + 6, true) ||
    data.getUint16(end + 8, true) !== data.getUint16(end + 10, true)
  )
    throw Error('Archive XLSX invalide.')
  const count = data.getUint16(end + 10, true),
    size = data.getUint32(end + 12, true),
    start = data.getUint32(end + 16, true)
  if (count > 1000 || start + size !== end) throw Error('Structure ZIP non prise en charge.')
  const files = new Map()
  let cursor = start
  for (let i = 0; i < count; i++) {
    if (cursor + 46 > end || data.getUint32(cursor, true) !== 0x02014b50)
      throw Error('Répertoire ZIP invalide.')
    const nameLen = data.getUint16(cursor + 28, true),
      extraLen = data.getUint16(cursor + 30, true),
      commentLen = data.getUint16(cursor + 32, true)
    const next = cursor + 46 + nameLen + extraLen + commentLen
    if (next > end) throw Error('Répertoire ZIP incomplet.')
    const name = decoder.decode(bytes.subarray(cursor + 46, cursor + 46 + nameLen))
    if (files.has(name)) throw Error('Entrée ZIP en double.')
    files.set(name, {
      flags: data.getUint16(cursor + 8, true),
      method: data.getUint16(cursor + 10, true),
      crc: data.getUint32(cursor + 16, true),
      compressed: data.getUint32(cursor + 20, true),
      size: data.getUint32(cursor + 24, true),
      offset: data.getUint32(cursor + 42, true)
    })
    cursor = next
  }
  if (cursor !== start + size) throw Error('Taille du répertoire ZIP incorrecte.')
  let expanded = 0
  async function read(name) {
    const f = files.get(name)
    if (!f) throw Error('Fichier XML manquant : ' + name)
    if (
      f.flags & 1 ||
      f.size > MAX_XML ||
      expanded + f.size > MAX_XML ||
      f.offset + 30 > start ||
      data.getUint32(f.offset, true) !== 0x04034b50
    )
      throw Error('Archive chiffrée, invalide ou trop volumineuse.')
    const at =
      f.offset + 30 + data.getUint16(f.offset + 26, true) + data.getUint16(f.offset + 28, true)
    if (at + f.compressed > start) throw Error('Entrée ZIP tronquée.')
    const raw = bytes.subarray(at, at + f.compressed)
    let result
    if (f.method === 0) result = raw
    else if (f.method === 8) {
      if (typeof DecompressionStream === 'undefined')
        throw Error('Ce navigateur ne prend pas en charge les fichiers Excel compressés.')
      const reader = new Blob([raw])
        .stream()
        .pipeThrough(new DecompressionStream('deflate-raw'))
        .getReader()
      const parts = []
      let n = 0
      try {
        for (;;) {
          const { value, done } = await reader.read()
          if (done) break
          n += value.length
          if (n > f.size || expanded + n > MAX_XML) {
            await reader.cancel()
            throw Error('Fichier Excel décompressé trop volumineux.')
          }
          parts.push(value)
        }
      } finally {
        reader.releaseLock()
      }
      result = concat(parts)
    } else throw Error('Compression ZIP non prise en charge.')
    if (result.length !== f.size || crc32(result) !== f.crc) throw Error('Fichier Excel corrompu.')
    expanded += result.length
    return decoder.decode(result)
  }
  return { has: (name) => files.has(name), read }
}

const escape = (v) =>
  String(v ?? '')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, '')
    .replace(
      /[&<>"']/g,
      (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' })[c]
    )
function column(index) {
  let result = ''
  for (let n = index + 1; n; n = Math.floor((n - 1) / 26))
    result = String.fromCharCode(65 + ((n - 1) % 26)) + result
  return result
}
function colIndex(ref) {
  const m = /^([A-Z]+)\d+$/.exec(ref)
  return m ? [...m[1]].reduce((n, c) => n * 26 + c.charCodeAt(0) - 64, 0) - 1 : -1
}

function worksheet(rows) {
  const width = rows.reduce((n, r) => Math.max(n, r.length), 1)
  const columns = Array.from({ length: width }, (_, i) => {
    const longest = rows.slice(0, 80).reduce((n, r) => Math.max(n, String(r[i] ?? '').length), 0)
    return (
      '<col min="' +
      (i + 1) +
      '" max="' +
      (i + 1) +
      '" width="' +
      Math.min(42, Math.max(12, longest + 3)) +
      '" customWidth="1"/>'
    )
  }).join('')
  const content = rows
    .map(
      (row, i) =>
        '<row r="' +
        (i + 1) +
        '">' +
        row
          .map((value, j) => {
            const ref = column(j) + (i + 1),
              style = i === 0 ? ' s="1"' : ''
            return typeof value === 'number' && Number.isFinite(value)
              ? '<c r="' + ref + '"' + style + '><v>' + value + '</v></c>'
              : '<c r="' +
                  ref +
                  '" t="inlineStr"' +
                  style +
                  '><is><t xml:space="preserve">' +
                  escape(value) +
                  '</t></is></c>'
          })
          .join('') +
        '</row>'
    )
    .join('')
  return (
    xmlHead +
    '<worksheet xmlns="' +
    xmlNS +
    '"><dimension ref="A1:' +
    column(width - 1) +
    Math.max(1, rows.length) +
    '"/><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="15"/><cols>' +
    columns +
    '</cols><sheetData>' +
    content +
    '</sheetData></worksheet>'
  )
}

export function buildWorkbook(sheets) {
  if (!sheets.length || sheets.length > 10) throw Error('Nombre de feuilles invalide.')
  let cells = 0
  const files = {}
  for (const [i, sheet] of sheets.entries()) {
    if (sheet.rows.length > 100001 || sheet.rows.some((r) => r.length > 2048))
      throw Error('Export trop volumineux.')
    cells += sheet.rows.reduce((n, r) => n + r.length, 0)
    if (cells > 250000) throw Error('Export limité à 250 000 cellules.')
    files['xl/worksheets/sheet' + (i + 1) + '.xml'] = worksheet(sheet.rows)
  }
  files['[Content_Types].xml'] =
    xmlHead +
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>' +
    sheets
      .map(
        (_, i) =>
          '<Override PartName="/xl/worksheets/sheet' +
          (i + 1) +
          '.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      )
      .join('') +
    '</Types>'
  files['_rels/.rels'] =
    xmlHead +
    '<Relationships xmlns="' +
    packageNS +
    '"><Relationship Id="rId1" Type="' +
    relNS +
    '/officeDocument" Target="xl/workbook.xml"/></Relationships>'
  files['xl/workbook.xml'] =
    xmlHead +
    '<workbook xmlns="' +
    xmlNS +
    '" xmlns:r="' +
    relNS +
    '"><bookViews><workbookView/></bookViews><sheets>' +
    sheets
      .map(
        (s, i) =>
          '<sheet name="' +
          escape(s.name.slice(0, 31)) +
          '" sheetId="' +
          (i + 1) +
          '" r:id="rId' +
          (i + 1) +
          '"/>'
      )
      .join('') +
    '</sheets></workbook>'
  files['xl/_rels/workbook.xml.rels'] =
    xmlHead +
    '<Relationships xmlns="' +
    packageNS +
    '">' +
    sheets
      .map(
        (_, i) =>
          '<Relationship Id="rId' +
          (i + 1) +
          '" Type="' +
          relNS +
          '/worksheet" Target="worksheets/sheet' +
          (i + 1) +
          '.xml"/>'
      )
      .join('') +
    '<Relationship Id="rIdStyles" Type="' +
    relNS +
    '/styles" Target="styles.xml"/></Relationships>'
  files['xl/styles.xml'] =
    xmlHead +
    '<styleSheet xmlns="' +
    xmlNS +
    '"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF0B695D"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'
  return zipStore(files)
}

function parseXml(xml) {
  if (/<!DOCTYPE|<!ENTITY/i.test(xml)) throw Error('Déclaration XML interdite.')
  const doc = new DOMParser().parseFromString(xml, 'application/xml')
  if (doc.getElementsByTagName('parsererror').length) throw Error('XML Excel invalide.')
  return doc
}
const elements = (doc, name) => Array.from(doc.getElementsByTagNameNS('*', name))
const texts = (doc) =>
  elements(doc, 't')
    .map((x) => x.textContent ?? '')
    .join('')
export async function readWorkbook(input) {
  const zip = openZip(input)
  const book = parseXml(await zip.read('xl/workbook.xml'))
  const rels = parseXml(await zip.read('xl/_rels/workbook.xml.rels'))
  const sheet =
    elements(book, 'sheet').find((s) => s.getAttribute('name') === 'Programme') ??
    elements(book, 'sheet')[0]
  const id = sheet?.getAttributeNS(relNS, 'id')
  const rel = elements(rels, 'Relationship').find((r) => r.getAttribute('Id') === id)
  const target = rel?.getAttribute('Target') ?? ''
  const path = target.startsWith('/') ? target.slice(1) : 'xl/' + target
  if (
    !rel ||
    rel.getAttribute('TargetMode') === 'External' ||
    !/^xl\/worksheets\/[A-Za-z0-9._-]+\.xml$/.test(path)
  )
    throw Error('Feuille Programme introuvable.')
  const sheetDoc = parseXml(await zip.read(path))
  const shared = zip.has('xl/sharedStrings.xml')
    ? elements(parseXml(await zip.read('xl/sharedStrings.xml')), 'si').map(texts)
    : []
  const rows = []
  for (const node of elements(sheetDoc, 'row')) {
    const rowIndex = Number(node.getAttribute('r') || rows.length + 1) - 1
    if (!Number.isInteger(rowIndex) || rowIndex < 0 || rowIndex > 2000)
      throw Error('Import limité à 2 000 séances.')
    if (rows[rowIndex]) throw Error('Lignes Excel en double.')
    const row = []
    for (const cell of elements(node, 'c')) {
      const col = cell.hasAttribute('r') ? colIndex(cell.getAttribute('r')) : row.length
      if (col < 0 || col > 63) throw Error('Trop de colonnes dans le modèle de programme.')
      if (col in row) throw Error('Cellules Excel en double.')
      const type = cell.getAttribute('t'),
        value = elements(cell, 'v')[0]?.textContent ?? ''
      if (elements(cell, 'f').length || type === 'e')
        throw Error(
          'Les formules et cellules en erreur ne sont pas importées. Colle les valeurs dans Excel.'
        )
      if (type === 's') {
        const index = Number(value)
        if (!/^\d+$/.test(value) || !Number.isInteger(index) || shared[index] == null)
          throw Error('Chaîne Excel invalide.')
        row[col] = shared[index]
      } else if (type === 'inlineStr') row[col] = texts(cell)
      else if (type === 'b') row[col] = value === '1' ? 'Oui' : 'Non'
      else if (type === 'd') row[col] = value.slice(0, 10)
      else if (!type || type === 'n') {
        if (value !== '' && !Number.isFinite(Number(value))) throw Error('Nombre Excel invalide.')
        row[col] = value === '' ? '' : Number(value)
      } else row[col] = value
    }
    rows[rowIndex] = row
  }
  for (let i = 0; i < rows.length; i++) rows[i] = rows[i] ?? []
  const date1904 = ['1', 'true'].includes(elements(book, 'workbookPr')[0]?.getAttribute('date1904'))
  return { rows, date1904 }
}

export function downloadWorkbook(name, sheets) {
  const bytes = buildWorkbook(sheets)
  const url = URL.createObjectURL(
    new Blob([bytes], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' })
  )
  const a = document.createElement('a')
  a.href = url
  a.download = name + '.xlsx'
  a.click()
  // Keep the URL valid while the browser starts saving the file.
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}
