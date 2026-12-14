// The same civil date as challenge scoring, independent of the browser time zone.
const formatter = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'America/Toronto',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit'
})
export function torontoDate(now = new Date()) {
  const parts = formatter.formatToParts(now)
  return ['year', 'month', 'day'].map((t) => parts.find((p) => p.type === t).value).join('-')
}
export function festiveTheme(date) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return undefined
  const day = date.slice(5)
  return day === '10-31'
    ? 'halloween'
    : day === '12-24' || day === '12-25'
      ? 'christmas'
      : undefined
}
export function effectiveEventTheme(saved, date) {
  return festiveTheme(date) ?? saved ?? 'original'
}
// No server calls. Refresh immediately on return to a suspended tab, and at most
// one minute after midnight in an open tab. Only notify consumers when the civil date changes.
export function watchTorontoDate({ window, document, onDate, now = () => new Date() }) {
  let lastDate
  const update = () => {
    const date = torontoDate(now())
    if (date !== lastDate) {
      lastDate = date
      onDate(date)
    }
  }
  update()
  const timer = window.setInterval(update, 60000)
  window.addEventListener('focus', update)
  document.addEventListener('visibilitychange', update)
  return () => {
    window.clearInterval(timer)
    window.removeEventListener('focus', update)
    document.removeEventListener('visibilitychange', update)
  }
}
