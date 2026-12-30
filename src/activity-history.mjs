// Merge a confirmed write by its primary key; preserve the server's history order.
export function applyActivityChange(history, id, row) {
  const remaining = history.filter((activity) => activity.id !== id)
  if (row) remaining.push(row)
  return remaining.sort(
    (a, b) => b.activity_date.localeCompare(a.activity_date) || a.id.localeCompare(b.id)
  )
}
