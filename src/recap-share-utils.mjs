// Shared, deterministic data and layout helpers. All exports stay in the browser.
const palettes = {
  original: ['#12374a', '#175c59', '#c0e1de'],
  forest: ['#153f37', '#246456', '#a6dfb5'],
  ocean: ['#193e68', '#24557e', '#8bd6ff'],
  volcano: ['#79392c', '#823c2b', '#ffc18a'],
  aurora: ['#49376f', '#594184', '#d8b8ff'],
  eclipse: ['#252b34', '#465260', '#eac978'],
  boreal: ['#20565c', '#28636b', '#a5e4e7'],
  halloween: ['#30213e', '#49304b', '#ffb36b'],
  christmas: ['#184b37', '#26563d', '#ffd6ce'],
  signature: ['#12334d', '#28516f', '#a7c8df'],
  rowing: ['#142e47', '#22506e', '#b4d9ef']
}
export function recapSharePalette(theme) {
  const [background, end, accent] = Object.hasOwn(palettes, theme)
    ? palettes[theme]
    : palettes.original
  return { background, end, accent }
}
export function recapShareLayout(format) {
  return format === 'story'
    ? {
        width: 1080,
        height: 1920,
        header: 200,
        label: 315,
        title: 380,
        date: 510,
        name: 546,
        hero: 585,
        heroH: 215,
        metrics: 827,
        metricH: 145,
        favorite: 1158,
        favoriteH: 155,
        medals: 1334,
        medalH: 334,
        medalRows: 2,
        footer: 1710
      }
    : {
        width: 1080,
        height: 1080,
        header: 44,
        label: 132,
        title: 184,
        date: 280,
        name: 310,
        hero: 330,
        heroH: 145,
        metrics: 492,
        metricH: 85,
        favorite: 694,
        favoriteH: 100,
        medals: 809,
        medalH: 148,
        medalRows: 1,
        footer: 1008
      }
}
// Select only earned medals, in their original order, with four cells per row.
export function recapShareMedals(medals, format, selectedIds) {
  const limit = recapShareLayout(format).medalRows * 4
  const unique = [...new Map((medals ?? []).map((m) => [m.id, m])).values()]
  const selected =
    selectedIds === undefined ? unique : unique.filter((m) => selectedIds.includes(m.id))
  const visible = selected.slice(0, limit)
  return { visible, remaining: unique.length - visible.length, limit, total: unique.length }
}
const fmt = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 })
export function recapShareNumber(value) {
  const n = Number(value)
  return fmt.format(Number.isFinite(n) ? n : 0)
}
export function recapShareRank(rank, count) {
  if (rank == null || !Number.isFinite(Number(rank)) || Number(rank) < 1 || Number(count) < 1)
    return ''
  return (
    (Number(rank) === 1 ? '1er' : recapShareNumber(rank) + 'e') +
    ' sur ' +
    recapShareNumber(count) +
    ' participant' +
    (Number(count) === 1 ? '' : 's')
  )
}
export function recapShareFavorite(sports) {
  return (
    [...(sports ?? [])]
      .filter((s) => Number(s.activities) > 0)
      .sort(
        (a, b) =>
          Number(b.points) - Number(a.points) ||
          Number(b.activities) - Number(a.activities) ||
          String(a.label).localeCompare(String(b.label), 'fr')
      )[0] ?? null
  )
}
// Break long titles on word boundaries; hard-wrap words when needed.
// At most two lines; the SVG also constrains width when a line is very wide.
export function recapShareLines(value, limit = 31, maxLines = 2) {
  const chars = Array.from(
    String(value ?? '')
      .replace(/\s+/g, ' ')
      .trim()
  )
  const lines = []
  while (chars.length && lines.length < maxLines) {
    if (chars.length <= limit) {
      lines.push(chars.join(''))
      break
    }
    if (lines.length === maxLines - 1) {
      lines.push(
        chars
          .slice(0, limit - 1)
          .join('')
          .trimEnd() + '…'
      )
      break
    }
    const breakpoint = chars.slice(0, limit + 1).lastIndexOf(' ')
    const cut = breakpoint > limit / 2 ? breakpoint : limit
    lines.push(chars.splice(0, cut).join('').trim())
    while (chars[0] === ' ') chars.shift()
  }
  return lines.length ? lines : ['']
}
export function recapShareFilename(event, format) {
  const slug =
    String(event ?? '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '')
      .slice(0, 70) || 'challenge'
  return 'zechallenge-bilan-' + slug + '-' + (format === 'story' ? 'story' : 'carre') + '.png'
}
