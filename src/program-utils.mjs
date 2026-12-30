// Dates without timezone conversion: the server supplies the current Toronto date.
export function addDays(date, days) {
  const d = new Date(date + 'T12:00:00Z')
  d.setUTCDate(d.getUTCDate() + days)
  return d.toISOString().slice(0, 10)
}

export function monday(date) {
  const day = new Date(date + 'T12:00:00Z').getUTCDay()
  return addDays(date, -((day + 6) % 7))
}

// Build the whole calendar in Monday-to-Sunday weeks, including empty weeks.
// The caller supplies the server's visible-through date, not the event's hidden end.
export function programCalendarWeeks(sessions, startsOn, visibleThrough) {
  if (!startsOn || !visibleThrough || startsOn > visibleThrough) return []
  const byWeek = new Map()
  for (const session of sessions) {
    if (session.session_date < startsOn || session.session_date > visibleThrough) continue
    const key = monday(session.session_date)
    const group = byWeek.get(key) ?? []
    group.push(session)
    byWeek.set(key, group)
  }
  const weeks = []
  for (let week = monday(startsOn); week <= visibleThrough; week = addDays(week, 7)) {
    weeks.push({ week, end: addDays(week, 6), sessions: byWeek.get(week) ?? [] })
  }
  return weeks
}

// Calendars reuse a handful of formats across potentially thousands of days.
const dateFormats = new Map()
export function dateLabel(date, options = { day: 'numeric', month: 'short' }) {
  const key = JSON.stringify(options)
  if (!dateFormats.has(key))
    dateFormats.set(key, new Intl.DateTimeFormat('fr-CA', { ...options, timeZone: 'UTC' }))
  return dateFormats.get(key).format(new Date(date + 'T12:00:00Z'))
}

export function sessionProgress(session) {
  if (session.is_rest || session.cancelled || !(Number(session.target) > 0)) return null
  return Math.min(1, Math.max(0, Number(session.quantity ?? 0) / Number(session.target)))
}

// Update only a session whose write was confirmed by the server.
export function applyProgramDeclaration(sessions, sessionId, quantity) {
  return sessions.map((session) =>
    session.id === sessionId ? { ...session, quantity, declared_at: null } : session
  )
}

export function programStats(sessions, today, start = '', end = '') {
  let planned = 0,
    completed = 0,
    partial = 0,
    sum = 0
  for (const s of sessions) {
    if (
      s.session_date > today ||
      (start && s.session_date < start) ||
      (end && s.session_date > end)
    )
      continue
    const progress = sessionProgress(s)
    if (progress === null) continue
    planned++
    if (progress === 1) completed++
    else if (progress > 0) partial++
    sum += progress
  }
  return { planned, completed, partial, adherence: planned ? (100 * sum) / planned : null }
}

export function programWeeks(sessions, today) {
  // Group once instead of filtering the entire program twice for every week.
  const groups = new Map()
  for (const session of sessions) {
    const week = monday(session.session_date)
    const group = groups.get(week) ?? []
    group.push(session)
    groups.set(week, group)
  }
  return [...groups.keys()].sort().map((week) => {
    const rows = groups.get(week)
    return {
      week,
      ...programStats(rows, today),
      // Do not reward a week while future scheduled sessions still remain.
      completeWeek: !rows.some((s) => s.session_date > today && sessionProgress(s) !== null)
    }
  })
}

export function programAchievements(
  sessions,
  today,
  endsOn,
  stats = programStats(sessions, today),
  weeks = programWeeks(sessions, today)
) {
  const first = stats.completed > 0,
    perfect = weeks.some((w) => w.completeWeek && w.planned && w.completed === w.planned),
    regular = stats.completed >= 20,
    finish = today >= endsOn && stats.planned > 0 && stats.completed === stats.planned
  return [
    { title: 'Premier pas', detail: 'Une séance terminée', icon: 'trophy:emerald', earned: first },
    {
      title: 'Semaine parfaite',
      detail: 'Toutes les séances d’une semaine terminées',
      icon: 'star:gold',
      earned: perfect
    },
    {
      title: 'La régularité',
      detail: '20 séances terminées',
      icon: 'medal:sapphire',
      earned: regular
    },
    { title: 'Jusqu’au bout', detail: 'Le programme terminé', icon: 'trophy:gold', earned: finish }
  ]
}

export const programColumns = [
  'Date',
  'Heure',
  'Séance',
  'Sport',
  'Objectif',
  'Unité',
  'Description',
  'Intensité',
  'Vidéo',
  'Repos',
  'Annulée',
  'Identifiant'
]

export function sessionRow(s, includeId = true) {
  return [
    s.session_date,
    s.starts_at?.slice(0, 5) || '',
    s.title,
    s.sport,
    s.target ?? '',
    s.unit,
    s.description,
    s.intensity,
    s.video_url,
    s.is_rest ? 'Oui' : 'Non',
    s.cancelled ? 'Oui' : 'Non',
    includeId ? (s.id ?? '') : ''
  ]
}

const normalized = (s) =>
  String(s ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .trim()
    .toLowerCase()
const string = (s) => String(s ?? '').trim()

// Excel dates may be native serials, ISO text, or day/month/year text.
// Round native dates to whole days, rejecting the imaginary 1900-02-29.
export function parseProgramDate(value, date1904 = false) {
  if (typeof value === 'number' || /^\d{1,7}(?:\.0+)?$/.test(string(value))) {
    const n = Number(value)
    if (
      !Number.isInteger(n) ||
      n < 0 ||
      n > (date1904 ? 2957003 : 2958465) ||
      (!date1904 && n === 60)
    )
      return ''
    return addDays(date1904 ? '1904-01-01' : '1899-12-31', date1904 || n < 60 ? n : n - 1)
  }
  let date = string(value)
  const fr = /^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/.exec(date)
  if (fr) date = fr[3] + '-' + fr[2].padStart(2, '0') + '-' + fr[1].padStart(2, '0')
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || date.startsWith('0000-')) return ''
  const d = new Date(date + 'T12:00:00Z')
  return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === date ? date : ''
}

function parseTime(value) {
  if (value === '' || value == null) return ''
  if (typeof value === 'number') {
    if (value < 0 || value >= 1) return null
    const minutes = Math.round(value * 1440)
    if (minutes >= 1440) return null
    return (
      String(Math.floor(minutes / 60)).padStart(2, '0') +
      ':' +
      String(minutes % 60).padStart(2, '0')
    )
  }
  const m = /^(\d{1,2}):(\d{2})(?::00)?$/.exec(string(value))
  return m && Number(m[1]) < 24 && Number(m[2]) < 60 ? m[1].padStart(2, '0') + ':' + m[2] : null
}

function parseBoolean(value) {
  const v = normalized(value)
  if (['', 'non', 'false', '0'].includes(v)) return false
  if (['oui', 'true', '1'].includes(v)) return true
  return null
}

export function validateProgramRows(rows, startsOn, endsOn, date1904 = false) {
  const errors = [],
    sessions = [],
    seen = new Set(),
    ids = new Set()
  const headers = rows[0]?.map(normalized) ?? []
  if (!['date', 'seance', 'sport', 'objectif', 'unite'].every((name) => headers.includes(name))) {
    return {
      sessions,
      errors: ['Colonnes requises : Date, Séance, Sport, Objectif, Unité. Utilise le modèle Excel.']
    }
  }
  if (headers.filter(Boolean).length !== new Set(headers.filter(Boolean)).size)
    return { sessions, errors: ['En-têtes en double.'] }
  if (rows.length > 2001) return { sessions, errors: ['Import limité à 2 000 séances.'] }
  for (let i = 1; i < rows.length; i++) {
    const row = rows[i] ?? []
    if (!row.some((cell) => string(cell))) continue
    const value = (name) => row[headers.indexOf(name)] ?? ''
    const date = parseProgramDate(value('date'), date1904)
    const time = parseTime(value('heure'))
    const title = string(value('seance'))
    const isRest = parseBoolean(value('repos'))
    const cancelled = parseBoolean(value('annulee'))
    const sport = isRest ? '' : string(value('sport'))
    const unit = isRest ? '' : string(value('unite'))
    const target = isRest ? null : Number(string(value('objectif')).replace(',', '.'))
    const description = string(value('description')),
      intensity = string(value('intensite'))
    const video = string(value('video')),
      id = string(value('identifiant'))
    const problem =
      !date || date < startsOn || date > endsOn
        ? 'date hors programme ou invalide'
        : time === null
          ? 'heure invalide'
          : !title || title.length > 120
            ? 'nom de séance invalide'
            : isRest === null || cancelled === null
              ? 'Repos et Annulée doivent valoir Oui ou Non'
              : !isRest &&
                  (!sport ||
                    sport.length > 100 ||
                    !unit ||
                    unit.length > 20 ||
                    !Number.isFinite(target) ||
                    target <= 0 ||
                    target > 1000000)
                ? 'sport, unité ou objectif invalide'
                : description.length > 5000 || intensity.length > 100
                  ? 'description ou intensité trop longue'
                  : video && (video.length > 500 || !/^https:\/\/[^\s]+$/.test(video))
                    ? 'lien vidéo HTTPS invalide'
                    : id &&
                        !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)
                      ? 'identifiant invalide'
                      : ''
    if (problem) {
      errors.push('Ligne ' + (i + 1) + ' : ' + problem)
      continue
    }
    const key = JSON.stringify([date, time, title.toLowerCase(), sport.toLowerCase()])
    if (seen.has(key) || (id && ids.has(id.toLowerCase()))) {
      errors.push('Ligne ' + (i + 1) + ' : séance ou identifiant en double')
      continue
    }
    seen.add(key)
    if (id) ids.add(id.toLowerCase())
    sessions.push({
      ...(id ? { id } : {}),
      session_date: date,
      starts_at: time || null,
      title,
      sport,
      unit,
      target,
      description,
      intensity,
      video_url: video,
      is_rest: isRest,
      cancelled
    })
  }
  if (!sessions.length && !errors.length) errors.push('Le fichier ne contient aucune séance.')
  return { sessions, errors }
}

// Keep the full summary and schedule. Optional worksheets share the same cell
// budget as the workbook writer; never promise two sheets that won't fit.
export function programExportSections(
  sessionCount,
  participantCount,
  activeSessionCount,
  declarationCount
) {
  const base = 12 * (sessionCount + 1) + 6 * (participantCount + 1)
  const matrix = (participantCount + 1) * (activeSessionCount + 1)
  const details = 8 * (declarationCount + 1)
  const budget = 250000 - base - 4 // information sheet, when needed
  const includeMatrix = matrix <= 120000 && matrix <= budget && participantCount <= 100000
  const includeDeclarations =
    declarationCount <= 12000 && details <= budget - (includeMatrix ? matrix : 0)
  return { includeMatrix, includeDeclarations }
}

// Do not display 100% for any incomplete session or program.
export function displayAdherence(value) {
  return value == null ? null : value < 100 ? Math.min(value, 99.99) : value
}
