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

// Les droits d’administration et le périmètre des éditions proviennent du contexte SQL.
// Un profil non chargé, déconnecté ou suspendu ne peut ouvrir aucun espace administratif.
export function administrationAccess({ active, isAdmin, managedIds, editions }) {
  const siteAdmin = active && isAdmin
  const allowed = new Set(managedIds)
  const managed = active ? editions.filter((event) => siteAdmin || allowed.has(event.id)) : []
  return { siteAdmin, eventAdmin: siteAdmin || managed.length > 0, editions: managed }
}

// Ne jamais conserver une édition disparue ou dont le droit de gestion a été retiré.
export function managedEditionId(editions, preferredId) {
  return editions.some((event) => event.id === preferredId) ? preferredId : (editions[0]?.id ?? '')
}
