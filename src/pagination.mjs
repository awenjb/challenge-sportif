// Supabase applies a per-response row limit. Read until an empty page, not
// merely a short page, so lower configured limits also work.
export async function fetchAllRows(fetchPage, pageSize = 250, isCurrent = () => true) {
  const rows = [],
    seen = new Set()
  while (isCurrent()) {
    const { data, error } = await fetchPage(rows.length, rows.length + pageSize - 1)
    if (!isCurrent()) return { data: [], error: null }
    if (error) throw error
    if (!Array.isArray(data)) throw Error('Réponse de données invalide')
    if (!data.length) return { data: rows, error: null }
    // A concurrent insertion can shift an offset and repeat a row. Never double-count it.
    for (const row of data) {
      if (row && typeof row === 'object' && typeof row.id === 'string') {
        if (seen.has(row.id)) throw Error('L’historique a changé pendant le chargement. Réessaie.')
        seen.add(row.id)
      }
    }
    rows.push(...data)
  }
  return { data: [], error: null }
}
