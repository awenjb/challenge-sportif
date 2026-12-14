// Semicolon CSV for French-language spreadsheets; neutralize formula injection.
export function csvText(rows) {
  return rows
    .map((row) =>
      row
        .map((value) => {
          let s = value == null ? '' : String(value)
          if (typeof value === 'string' && /^[\s\uFEFF]*[=+\-@]/.test(s)) s = "'" + s
          return '"' + s.replace(/"/g, '""') + '"'
        })
        .join(';')
    )
    .join('\r\n')
}
