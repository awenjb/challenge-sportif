// Aperçu seulement. Le résultat officiel est calculé dans PostgreSQL.
export function weeklyPoints(quantity, unitsPerPoint, fullRateLimit, excessRate = 0) {
  if (![quantity, unitsPerPoint, excessRate].every(Number.isFinite) || quantity < 0 || unitsPerPoint <= 0 || excessRate < 0 || excessRate > 1 || (fullRateLimit !== null && (!Number.isFinite(fullRateLimit) || fullRateLimit < 0))) throw new RangeError('Barème invalide');
  const full = fullRateLimit === null ? quantity : Math.min(quantity, fullRateLimit);
  return (full + (quantity - full) * excessRate) / unitsPerPoint;
}
export function weekStart(date) {
  const d = new Date(date + 'T00:00:00Z');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !Number.isFinite(d.getTime()) || d.toISOString().slice(0,10) !== date) throw new RangeError('Date invalide');
  d.setUTCDate(d.getUTCDate() - (d.getUTCDay()+6)%7);
  return d.toISOString().slice(0,10);
}
