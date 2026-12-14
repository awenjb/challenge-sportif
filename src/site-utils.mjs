// Only accept YouTube IDs or URLs on the official YouTube hosts.
export function youtubeId(input) {
  const s = input.trim()
  if (!s) return null
  const valid = (v) => typeof v === 'string' && /^[A-Za-z0-9_-]{11}$/.test(v)
  if (valid(s)) return s
  let u
  try {
    u = new URL(s)
  } catch {
    throw Error('Lien YouTube invalide')
  }
  if (u.protocol !== 'https:' && u.protocol !== 'http:') throw Error('Lien YouTube invalide')
  const h = u.hostname.toLowerCase(),
    p = u.pathname.split('/').filter(Boolean)
  let id = null
  if (h === 'youtu.be') id = p[0]
  else if (
    [
      'youtube.com',
      'www.youtube.com',
      'm.youtube.com',
      'www.youtube-nocookie.com',
      'youtube-nocookie.com'
    ].includes(h)
  )
    id =
      p[0] === 'watch'
        ? u.searchParams.get('v')
        : ['embed', 'shorts', 'live'].includes(p[0])
          ? p[1]
          : null
  if (!valid(id)) throw Error('Lien YouTube invalide')
  return id
}
export function timelineSeries(t) {
  const from = Date.parse(t.starts_on + 'T00:00:00Z'),
    to = Date.parse(t.ends_on + 'T00:00:00Z')
  if (!Number.isFinite(from) || !Number.isFinite(to) || to < from) return { dates: [], series: [] }
  const day = 86400000,
    count = Math.floor((to - from) / day) + 1
  // For unusually long editions, retain endpoints and evenly spaced dates.
  const step = Math.max(1, Math.ceil(count / 1000)),
    indexes = []
  for (let i = 0; i < count; i += step) indexes.push(i)
  if (indexes[indexes.length - 1] !== count - 1) indexes.push(count - 1)
  const dates = indexes.map((i) => new Date(from + i * day).toISOString().slice(0, 10))
  return {
    dates,
    series: t.members.map((m) => {
      const p = [...m.points].sort((a, b) => a.date.localeCompare(b.date))
      let i = 0,
        value = 0
      return {
        id: m.id,
        name: m.name,
        values: dates.map((d) => {
          while (i < p.length && p[i].date <= d) {
            value = Number(p[i].points)
            i++
          }
          return value
        })
      }
    })
  }
}
