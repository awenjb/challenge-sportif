export function eventLifecycle(event, today) {
  if (event.archived || event.status === 'closed' || event.ends_on < today)
    return { label: 'Clôturé', style: 'closed' }
  if (event.status === 'draft') return { label: 'Brouillon', style: 'draft' }
  if (event.starts_on > today) return { label: 'À venir', style: 'draft' }
  return { label: 'En cours', style: 'published' }
}
