export function visibleEditions(editions, isAdmin) {
  return editions.filter((c) => isAdmin || c.status !== 'draft')
}
export function showEditionStatus(edition, isAdmin) {
  return isAdmin
}
export function editionStatus(edition) {
  return edition.archived
    ? 'Archivé'
    : edition.status === 'draft'
      ? 'Brouillon'
      : edition.status === 'closed'
        ? 'Clôturé'
        : edition.status === 'published'
          ? 'Publié'
          : edition.status
}
export function editionOptionLabel(edition, isAdmin) {
  return (
    edition.name + (showEditionStatus(edition, isAdmin) ? ' (' + editionStatus(edition) + ')' : '')
  )
}
