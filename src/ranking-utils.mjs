// Keep the UI order identical to the authoritative RPC, including tied scores.
export function sortRankRows(rows, mode) {
  const key = mode === 'week' ? 'weekly_rank' : mode === 'quotas' ? 'quota_rank' : 'total_rank'
  const score = (r) =>
    Number(mode === 'week' ? r.weekly_points : mode === 'quotas' ? r.quota_count : r.points)
  if (rows.every((r) => Number.isInteger(Number(r[key])) && Number(r[key]) > 0))
    return [...rows].sort((a, b) => Number(a[key]) - Number(b[key]))
  if (mode === 'total') return [...rows]
  return [...rows].sort(
    (a, b) =>
      score(b) - score(a) ||
      (mode === 'quotas' ? Number(b.points) - Number(a.points) : 0) ||
      a.name.localeCompare(b.name, 'fr') ||
      a.id.localeCompare(b.id)
  )
}
export function rankMovement(row, mode) {
  const delta = mode === 'total' ? row.rank_change : mode === 'week' ? row.weekly_rank_change : null
  if (delta == null || !Number.isFinite(Number(delta))) return null
  const n = Number(delta),
    a = Math.abs(n)
  return n === 0
    ? { kind: 'stable', text: '–', label: 'Position stable depuis le début de la journée' }
    : {
        kind: n > 0 ? 'up' : 'down',
        text: (n > 0 ? '↑ ' : '↓ ') + a,
        label:
          a +
          ' place' +
          (a === 1 ? '' : 's') +
          (n > 0 ? ' gagnée' : ' perdue') +
          (a === 1 ? '' : 's') +
          ' depuis le début de la journée'
      }
}

// Filter an already sorted ranking without losing the official positions.
export function rankingWindow(rows, display, ownId) {
  const index = ownId == null ? -1 : rows.findIndex((r) => r.id === ownId)
  const fallback = display === 'near' && index < 0
  const start = display === 'near' && !fallback ? Math.max(0, index - 5) : 0
  const end =
    display === 'near' && !fallback
      ? Math.min(rows.length, index + 6)
      : display === 'top' || fallback
        ? Math.min(rows.length, 10)
        : rows.length
  return {
    entries: rows.slice(start, end).map((row, i) => ({ row, rank: start + i + 1 })),
    ownRank: index < 0 ? null : index + 1,
    fallback
  }
}

// Neighbour gaps use the complete authoritative order, not the visible page.
export function rankingGaps(sorted, ownId, mode) {
  if (mode === 'quotas' || ownId == null) return null
  const i = sorted.findIndex((r) => r.id === ownId)
  if (i < 0) return null
  const value = (r) =>
    r == null
      ? null
      : r[mode === 'week' ? 'weekly_points' : 'points'] == null
        ? null
        : Number(r[mode === 'week' ? 'weekly_points' : 'points'])
  const own = value(sorted[i])
  if (own == null || !Number.isFinite(own)) return null
  const gap = (r, sign) => {
    const n = value(r)
    return n == null || !Number.isFinite(n)
      ? null
      : Math.max(0, Math.round((n - own) * sign * 100) / 100)
  }
  return {
    ahead: gap(sorted[i - 1], 1),
    behind: gap(sorted[i + 1], -1),
    leader: gap(sorted[0], 1),
    position: i + 1,
    total: sorted.length
  }
}
