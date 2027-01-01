// Shared calendar and participant views for program events. SQL owns the ranking
// and mutations; local statistics use the same capped per-session calculation.
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { db } from './supabase'
import { rpc, err } from './admin-common'
import { readWithTimeout } from './read-timeout.mjs'
import { useDeclarationTargets, DeclarationTargets } from './DeclarationTargets'
import { otherActiveEvents } from './declaration-targets.mjs'
import { Glyph, Progress, Status } from './ui'
import { Medal } from './SuccessMedal'
import { EventRegulation } from './EventRegulation'
import type { EventCard } from './EventPortal'
import {
  addDays,
  monday,
  dateLabel,
  displayAdherence,
  sessionProgress,
  applyProgramDeclaration,
  programStats,
  programWeeks,
  programCalendarWeeks,
  programAchievements,
  programColumns,
  sessionRow
} from './program-utils.mjs'
import type { ProgramSession, ProgramStats, ProgramRank } from './program-utils.mjs'

export type ProgramData = {
  today: string
  ranking_enabled: boolean
  hide_future_weeks?: boolean
  visible_through?: string
  sessions: ProgramSession[]
  ranking: ProgramRank[]
  can_export?: boolean
}
const percentFormat = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 })
const quantityFormat = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 6 })
export const percent = (n: number | null) =>
  n == null ? '—' : percentFormat.format(displayAdherence(n)!) + ' %'
export const qty = (n: number | null | undefined) => (n == null ? '—' : quantityFormat.format(n))

// Discard obsolete reads on navigation and keep mutations independent of page state.
export function useProgramData(id: string, manager = false) {
  const key = id + '|' + manager
  const scope = useRef(key)
  scope.current = key
  const [snapshot, setSnapshot] = useState<{ key: string; data: ProgramData } | null>(null)
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(true)
  const [revision, setRevision] = useState(0)
  const activeRead = useRef<AbortController | null>(null)
  const data = snapshot?.key === key ? snapshot.data : null
  const refresh = useCallback(() => {
    // Cancel a previous read immediately: it may contain data from before a
    // declaration was committed, even if its response arrives afterwards.
    activeRead.current?.abort()
    setLoading(true)
    setRevision((n) => n + 1)
  }, [])
  useEffect(() => {
    const controller = new AbortController()
    activeRead.current = controller
    const current = () => !controller.signal.aborted && scope.current === key
    setLoading(true)
    setError('')
    if (!db) {
      setError('Supabase non configuré')
      setLoading(false)
      activeRead.current = null
      return
    }
    let retainSnapshot = !manager // A network failure or timeout may keep confirmed data.
    void readWithTimeout(
      db.rpc(manager ? 'admin_program_read' : 'program_read', { p_challenge: id }),
      20000,
      controller.signal
    )
      .then(({ data, error, status }) => {
        if (error) {
          // A network/server outage is different from denied access. Only
          // retain a previously authorized participant snapshot for the former.
          retainSnapshot = !manager && (status === 0 || status >= 500)
          throw error
        }
        if (!data) {
          retainSnapshot = false
          throw { message: 'Programme indisponible', code: 'P0002' }
        }
        if (current()) setSnapshot({ key, data: data as ProgramData })
      })
      .catch((e) => {
        if (current()) {
          // Access errors and missing data must never leave a stale private
          // program visible. Timeouts/network failure retain confirmed data.
          if (!retainSnapshot) setSnapshot(null)
          setError(err(e))
        }
      })
      .finally(() => {
        if (current()) setLoading(false)
        if (activeRead.current === controller) activeRead.current = null
      })
    return () => {
      controller.abort()
      if (activeRead.current === controller) activeRead.current = null
    }
  }, [id, manager, key, revision])
  // Refresh only while visible, throttle rapid focus events and never restart
  // a pending automatic read. Explicit reload and confirmed writes can abort it.
  useEffect(() => {
    let last = Date.now()
    const refreshVisible = () => {
      if (document.visibilityState !== 'visible' || activeRead.current || Date.now() - last < 15000)
        return
      last = Date.now()
      refresh()
    }
    const timer = window.setInterval(refreshVisible, manager ? 300000 : 60000)
    window.addEventListener('focus', refreshVisible)
    document.addEventListener('visibilitychange', refreshVisible)
    return () => {
      window.clearInterval(timer)
      window.removeEventListener('focus', refreshVisible)
      document.removeEventListener('visibilitychange', refreshVisible)
    }
  }, [refresh, manager, key])
  const confirmActivity = (sessionId: string, quantity: number | null) => {
    if (scope.current !== key) return
    activeRead.current?.abort()
    setSnapshot((previous) =>
      previous?.key === key
        ? {
            key,
            data: {
              ...previous.data,
              sessions: applyProgramDeclaration(previous.data.sessions, sessionId, quantity)
            }
          }
        : previous
    )
    refresh()
  }
  return { data, error, loading, refresh, confirmActivity }
}

export function ProgramReadStatus({ error, retry }: { error: string; retry: () => void }) {
  return (
    <section>
      <p role={error ? 'alert' : 'status'}>{error || 'Chargement du programme…'}</p>
      {error && (
        <button className="outline" type="button" onClick={retry}>
          Réessayer
        </button>
      )}
    </section>
  )
}

function sessionState(s: ProgramSession, today: string, manager = false) {
  if (s.cancelled) return { label: 'Annulée', kind: 'rest' }
  if (s.is_rest) return { label: 'Repos', kind: 'rest' }
  if (manager) return { label: s.locked ? 'Déclarations reçues' : 'Planifiée', kind: 'planned' }
  const done = sessionProgress(s) ?? 0
  if (done === 1) return { label: 'Terminée', kind: 'complete' }
  if (done > 0) return { label: 'Partielle · ' + percent(done * 100), kind: 'partial' }
  return s.session_date <= today
    ? { label: 'À déclarer', kind: 'due' }
    : { label: 'Planifiée', kind: 'planned' }
}

const monthStart = (d: string) => d.slice(0, 7) + '-01'
function nextMonth(d: string, shift: number) {
  const date = new Date(monthStart(d) + 'T12:00:00Z')
  date.setUTCMonth(date.getUTCMonth() + shift)
  return date.toISOString().slice(0, 10)
}

export function ProgramCalendar({
  event,
  sessions,
  today,
  selectedId,
  onSelect,
  manager = false,
  onPeriodChange
}: {
  event: EventCard
  sessions: ProgramSession[]
  today: string
  selectedId: string
  onSelect: (id: string) => void
  manager?: boolean
  onPeriodChange?: (date: string) => void
}) {
  const initial =
    today < event.starts_on ? event.starts_on : today > event.ends_on ? event.ends_on : today
  const [anchor, setAnchor] = useState(initial)
  const [view, setView] = useState<'week' | 'month'>('week')
  const first = view === 'week' ? monday(anchor) : monday(monthStart(anchor))
  const last =
    view === 'week' ? addDays(first, 6) : addDays(monday(addDays(nextMonth(anchor, 1), -1)), 6)
  const shift = (n: number) => {
    const next = view === 'week' ? addDays(anchor, n * 7) : nextMonth(anchor, n)
    setAnchor(next)
  }
  useEffect(() => {
    onPeriodChange?.(monday(anchor))
  }, [anchor]) // selected period is the source for week duplication.
  return (
    <div className="program-calendar">
      <div className="program-calendar-toolbar">
        <div className="program-calendar-period">
          <button
            type="button"
            className="outline"
            aria-label="Période précédente"
            disabled={(view === 'week' ? first : monthStart(anchor)) <= event.starts_on}
            onClick={() => shift(-1)}
          >
            ‹
          </button>
          <strong>
            {view === 'week'
              ? dateLabel(first) +
                ' – ' +
                dateLabel(last, { day: 'numeric', month: 'long', year: 'numeric' })
              : dateLabel(anchor, { month: 'long', year: 'numeric' })}
          </strong>
          <button
            type="button"
            className="outline"
            aria-label="Période suivante"
            disabled={(view === 'week' ? last : addDays(nextMonth(anchor, 1), -1)) >= event.ends_on}
            onClick={() => shift(1)}
          >
            ›
          </button>
        </div>
        <div className="program-view-switch">
          <button
            type="button"
            className={view === 'week' ? '' : 'outline'}
            aria-pressed={view === 'week'}
            onClick={() => setView('week')}
          >
            Semaine
          </button>
          <button
            type="button"
            className={view === 'month' ? '' : 'outline'}
            aria-pressed={view === 'month'}
            onClick={() => setView('month')}
          >
            Mois
          </button>
          <button type="button" className="outline" onClick={() => setAnchor(initial)}>
            Aujourd’hui
          </button>
        </div>
      </div>
      <ProgramDaysGrid
        event={event}
        sessions={sessions}
        today={today}
        first={first}
        last={last}
        selectedId={selectedId}
        onSelect={onSelect}
        manager={manager}
        month={view === 'month' ? monthStart(anchor) : undefined}
      />
    </div>
  )
}

// Shared day grid: one navigable period for coaches, fixed weeks for participants.
function ProgramDaysGrid({
  event,
  sessions,
  today,
  first,
  last,
  selectedId,
  onSelect,
  manager = false,
  month
}: {
  event: Pick<EventCard, 'starts_on' | 'ends_on'>
  sessions: ProgramSession[]
  today: string
  first: string
  last: string
  selectedId: string
  onSelect: (id: string) => void
  manager?: boolean
  month?: string
}) {
  const days: string[] = []
  for (let d = first; d <= last; d = addDays(d, 1)) days.push(d)
  const byDay = useMemo(() => {
    const map = new Map<string, ProgramSession[]>()
    for (const s of sessions) {
      const current = map.get(s.session_date) ?? []
      current.push(s)
      map.set(s.session_date, current)
    }
    return map
  }, [sessions])
  return (
    <div className={'program-calendar-grid ' + (month ? 'program-month' : 'program-week')}>
      {days.map((day) => {
        const outside =
          day < event.starts_on || day > event.ends_on || (month && monthStart(day) !== month)
        return (
          <div
            key={day}
            className={
              'program-day' +
              (outside ? ' program-day-outside' : '') +
              (day === today ? ' program-today' : '')
            }
          >
            <div className="program-day-title">
              <span>{dateLabel(day, { weekday: 'short' })}</span>
              <strong>{Number(day.slice(-2))}</strong>
            </div>
            {(outside ? [] : (byDay.get(day) ?? [])).map((s) => {
              const state = sessionState(s, today, manager)
              return (
                <button
                  key={s.id}
                  type="button"
                  className={
                    'program-session program-session-' +
                    state.kind +
                    (selectedId === s.id ? ' program-session-selected' : '')
                  }
                  aria-pressed={selectedId === s.id}
                  onClick={() => onSelect(s.id)}
                >
                  <strong>
                    {s.starts_at ? s.starts_at.slice(0, 5) + ' · ' : ''}
                    {s.title}
                  </strong>
                  {!s.is_rest && (
                    <small>
                      {qty(s.target)} {s.unit} · {s.sport}
                    </small>
                  )}
                  <small className="program-state">{state.label}</small>
                </button>
              )
            })}
          </div>
        )
      })}
    </div>
  )
}

export function SessionDetails({
  session,
  today,
  manager = false,
  children
}: {
  session: ProgramSession
  today: string
  manager?: boolean
  children?: React.ReactNode
}) {
  const state = sessionState(session, today, manager),
    progress = sessionProgress(session)
  return (
    <article className="program-session-detail">
      <div className="section-heading">
        <h3>{session.title}</h3>
        <span className={'program-status program-status-' + state.kind}>{state.label}</span>
      </div>
      <p className="sub">
        {dateLabel(session.session_date, { weekday: 'long', day: 'numeric', month: 'long' })}
        {session.starts_at && ' · ' + session.starts_at.slice(0, 5)}
      </p>
      {!session.is_rest && (
        <div className="program-detail-meta">
          <strong>{session.sport}</strong>
          <span>
            Objectif : {qty(session.target)} {session.unit}
          </span>
          {session.intensity && <span>Intensité : {session.intensity}</span>}
        </div>
      )}
      {session.description && <p className="program-description">{session.description}</p>}
      {/^https:\/\/[^\s]+$/.test(session.video_url) && (
        <p>
          <a href={session.video_url} target="_blank" rel="noopener noreferrer">
            Voir la vidéo explicative
          </a>
        </p>
      )}
      {!manager && progress !== null && (
        <>
          <Progress value={progress * 100} limit={100} label="Réalisation de la séance" />
          <p className="sub">
            {qty(session.quantity ?? 0)} / {qty(session.target)} {session.unit} ·{' '}
            {percent(progress * 100)}
          </p>
        </>
      )}
      {children}
    </article>
  )
}

function ProgramWeekPanel({
  event,
  sessions,
  today,
  week,
  end,
  selectedId,
  onSelect,
  canLog,
  onDeclare,
  activityBusy
}: {
  event: Pick<EventCard, 'starts_on' | 'ends_on'>
  sessions: ProgramSession[]
  today: string
  week: string
  end: string
  selectedId: string
  onSelect: (id: string) => void
  canLog: (session: ProgramSession) => boolean
  onDeclare: (session: ProgramSession) => void
  activityBusy: boolean
}) {
  const selected = sessions.find((session) => session.id === selectedId)
  const current = monday(today) === week
  return (
    <div className={'program-week-panel' + (current ? ' program-week-current' : '')}>
      <div className="program-week-heading">
        <h3>
          {dateLabel(week)} – {dateLabel(end, { day: 'numeric', month: 'long', year: 'numeric' })}
        </h3>
        {current && <span className="program-status">Semaine en cours</span>}
      </div>
      {sessions.length ? (
        <div className="program-calendar program-calendar-static">
          <ProgramDaysGrid
            event={event}
            sessions={sessions}
            today={today}
            first={week}
            last={end}
            selectedId={selectedId}
            onSelect={(id) => onSelect(id === selectedId ? '' : id)}
          />
        </div>
      ) : (
        <p className="sub">Aucune séance planifiée cette semaine.</p>
      )}
      {selected && (
        <SessionDetails session={selected} today={today}>
          {canLog(selected) && (
            <button type="button" disabled={activityBusy} onClick={() => onDeclare(selected)}>
              {selected.quantity != null ? 'Modifier l’activité' : 'Déclarer cette séance'}
            </button>
          )}
        </SessionDetails>
      )}
    </div>
  )
}

export function ProgramStatsCards({ stats }: { stats: ProgramStats }) {
  return (
    <div className="program-stats">
      <div>
        <small>Séances prévues à ce jour</small>
        <strong>{stats.planned}</strong>
      </div>
      <div>
        <small>Terminées</small>
        <strong>{stats.completed}</strong>
      </div>
      <div>
        <small>Partielles</small>
        <strong>{stats.partial}</strong>
      </div>
      <div>
        <small>Assiduité</small>
        <strong>{percent(stats.adherence)}</strong>
      </div>
    </div>
  )
}

export function ProgramRankingTable({
  ranking,
  userId,
  managerActions
}: {
  ranking: ProgramRank[]
  userId?: string
  managerActions?: (r: ProgramRank) => React.ReactNode
}) {
  return (
    <div className="scroll">
      <table className="program-ranking">
        <thead>
          <tr>
            <th>Rang</th>
            <th>Participant</th>
            <th>Séances terminées</th>
            <th>Assiduité</th>
            {managerActions && <th>Actions</th>}
          </tr>
        </thead>
        <tbody>
          {ranking.map((r) => (
            <tr key={r.user_id} className={r.user_id === userId ? 'program-own-row' : ''}>
              <td>{r.rank ?? '—'}</td>
              <td>
                {r.name}
                {r.user_id === userId && ' (toi)'}
              </td>
              <td>
                {r.completed} / {r.planned}
                {r.partial > 0 && <small className="sub"> · {r.partial} partielle(s)</small>}
              </td>
              <td>
                <strong>{percent(r.adherence)}</strong>
                {r.adherence !== null && (
                  <Progress value={r.adherence} limit={100} label={'Assiduité : ' + r.name} />
                )}
              </td>
              {managerActions && <td>{managerActions(r)}</td>}
            </tr>
          ))}
        </tbody>
      </table>
      {!ranking.length && <p className="sub">Aucun participant.</p>}
    </div>
  )
}

export default function ProgramParticipant({
  event,
  userId,
  enrolledEvents,
  onChanged
}: {
  event: EventCard
  userId: string
  enrolledEvents: EventCard[]
  onChanged: () => void
}) {
  const read = useProgramData(event.id)
  const [tab, setTab] = useState('Accueil')
  const [selectedId, setSelectedId] = useState('')
  const [activityId, setActivityId] = useState('')
  const [quantity, setQuantity] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const lock = useRef(false)
  const data = read.data
  const canLog = (s: ProgramSession) =>
    event.status === 'published' &&
    !event.archived &&
    !s.is_rest &&
    !s.cancelled &&
    !!data &&
    s.session_date <= data.today
  const selectedSession = data?.sessions.find((s) => s.id === activityId)
  const declarationTargets = useDeclarationTargets({
    userId,
    eventId: event.id,
    targetId: selectedSession?.id ?? '',
    kind: 'program',
    date: selectedSession?.session_date ?? '',
    enabled:
      tab === 'Activités' &&
      !!selectedSession &&
      selectedSession.quantity == null &&
      canLog(selectedSession) &&
      otherActiveEvents(enrolledEvents, event.id, selectedSession.session_date, data?.today ?? '')
  })
  const chooseActivity = (s: ProgramSession) => {
    if (busy) return
    setActivityId(s.id)
    setQuantity(s.quantity == null ? '' : String(s.quantity))
    setTab('Activités')
    setError('')
    setMessage('')
  }
  async function mutate(session: ProgramSession, remove = false) {
    if (
      lock.current ||
      !canLog(session) ||
      (!remove && session.quantity == null && declarationTargets.loading)
    )
      return
    const amount = Number(quantity.replace(',', '.'))
    if (!remove && (!Number.isFinite(amount) || amount <= 0 || amount > 1000000)) {
      setError('Saisis une quantité valide.')
      return
    }
    lock.current = true
    setBusy(true)
    setError('')
    setMessage('')
    try {
      let count = 1
      if (!remove && session.quantity == null) {
        count = (await declarationTargets.declare(amount)).count
      } else {
        await rpc(remove ? 'program_delete_activity' : 'program_log_activity', {
          p_challenge: event.id,
          p_session: session.id,
          ...(!remove ? { p_quantity: amount } : {})
        })
      }
      setMessage(
        remove
          ? 'Activité supprimée.'
          : count > 1
            ? 'Activité enregistrée dans ' + count + ' événements.'
            : 'Activité enregistrée.'
      )
      setActivityId('')
      setQuantity('')
      read.confirmActivity(session.id, remove ? null : amount)
      onChanged()
    } catch (e) {
      setError(err(e))
    } finally {
      lock.current = false
      setBusy(false)
    }
  }
  // Keep the calendar and statistics stable while the user edits a quantity.
  // The backend cutoff is authoritative, also for the local calendar.
  const visibleThrough = data?.visible_through ?? event.ends_on
  const weeks = useMemo(
    () => (data ? programCalendarWeeks(data.sessions, event.starts_on, visibleThrough) : []),
    [data, event.starts_on, visibleThrough]
  )
  const statistics = useMemo(() => {
    if (!data) return null
    const total = programStats(data.sessions, data.today)
    const weeks = programWeeks(data.sessions, data.today)
    return {
      total,
      weeks,
      achievements: programAchievements(data.sessions, data.today, event.ends_on, total, weeks)
    }
  }, [data?.sessions, data?.today, event.ends_on])
  if (!data || !statistics) return <ProgramReadStatus error={read.error} retry={read.refresh} />
  const sessions = data.sessions
  const selected = sessions.find((s) => s.id === activityId)
  const available = sessions.filter(canLog)
  const stats = statistics.total
  const visibleEvent = { starts_on: event.starts_on, ends_on: visibleThrough }
  const weekStart = monday(data.today),
    weekEnd = addDays(weekStart, 6)
  const currentWeek = weeks.find((week) => week.week === weekStart)
  const weekPanelProps = {
    event: visibleEvent,
    today: data.today,
    selectedId,
    onSelect: setSelectedId,
    canLog,
    onDeclare: chooseActivity,
    activityBusy: busy
  }
  const achievements = statistics.achievements
  const currentTab = tab === 'Classements' && !data.ranking_enabled ? 'Accueil' : tab
  const tabs = [
    { name: 'Accueil', icon: 'home' },
    { name: 'Programme', icon: 'calendar' },
    { name: 'Activités', icon: 'activity' },
    ...(data.ranking_enabled ? [{ name: 'Classements', icon: 'trophy' }] : [])
  ] as const
  return (
    <div className="program-space">
      <section className="program-header">
        <div>
          <small className="eyebrow">PROGRAMME D’ENTRAÎNEMENT</small>
          <h1>{event.name}</h1>
          <p className="sub">
            {dateLabel(event.starts_on)} –{' '}
            {dateLabel(event.ends_on, { day: 'numeric', month: 'long', year: 'numeric' })}
          </p>
        </div>
        <div>
          <Status status={event.status} archived={event.archived} />
          <button type="button" className="outline" onClick={read.refresh} disabled={read.loading}>
            <Glyph name="refresh" size={16} /> Actualiser
          </button>
        </div>
      </section>
      <nav className="main-nav program-nav" aria-label="Navigation du programme">
        {tabs.map((t) => (
          <button
            key={t.name}
            type="button"
            className={currentTab === t.name ? 'selected' : ''}
            aria-current={currentTab === t.name ? 'page' : undefined}
            onClick={() => {
              setTab(t.name)
              setError('')
              setMessage('')
            }}
          >
            <Glyph name={t.icon as 'home' | 'calendar' | 'activity' | 'trophy'} />
            {t.name}
          </button>
        ))}
      </nav>
      {error && (
        <p className="admin-error" role="alert">
          {error}
        </p>
      )}
      {message && (
        <p className="notice" role="status">
          {message}
        </p>
      )}
      {read.loading && (
        <p className="sub" role="status">
          Actualisation du programme et du classement…
        </p>
      )}
      {read.error && (
        <p className="admin-error" role="alert">
          Le programme n’a pas pu être actualisé. {read.error}{' '}
          <button type="button" className="link" onClick={read.refresh}>
            Réessayer
          </button>
        </p>
      )}
      {currentTab === 'Accueil' && (
        <>
          <section>
            <div className="section-heading program-home-week-title">
              <h2 className="section-title section-title-blue">
                <Glyph name="calendar" /> Cette semaine
              </h2>
              <button type="button" className="outline" onClick={() => setTab('Programme')}>
                Voir tout le programme
              </button>
            </div>
            {currentWeek ? (
              <ProgramWeekPanel {...weekPanelProps} {...currentWeek} />
            ) : (
              <p className="sub">
                {event.starts_on > weekEnd
                  ? 'Le programme commence le ' +
                    dateLabel(event.starts_on, { day: 'numeric', month: 'long', year: 'numeric' }) +
                    '.'
                  : 'Aucune séance du programme pour la semaine en cours.'}
              </p>
            )}
          </section>
          <section>
            <h2 className="section-title section-title-blue">
              <Glyph name="activity" /> Ma progression
            </h2>
            {event.description && <p className="program-description">{event.description}</p>}
            {event.has_regulation && (
              <EventRegulation id={event.id} label="Règlement du programme" />
            )}
            <ProgramStatsCards stats={stats} />
            <p className="sub">
              L’assiduité est calculée sur les séances prévues à ce jour, sans les repos ni les
              séances annulées. Chaque objectif est plafonné à 100 %.
            </p>
          </section>
          <section>
            <h2>Suivi par semaine</h2>
            <div className="program-week-stats">
              {statistics.weeks
                .filter((w) => w.week <= data.today)
                .map((w) => (
                  <div key={w.week}>
                    <span>{dateLabel(w.week)}</span>
                    <Progress
                      value={w.adherence ?? 0}
                      limit={100}
                      label={'Semaine du ' + dateLabel(w.week)}
                    />
                    <strong>{percent(w.adherence)}</strong>
                    <small>
                      {w.completed}/{w.planned} terminées
                    </small>
                  </div>
                ))}
            </div>
          </section>
          <section>
            <h2>Succès du programme</h2>
            <div className="program-achievements">
              {achievements.map((a) => (
                <div className={a.earned ? '' : 'program-locked-achievement'} key={a.title}>
                  <Medal icon={a.icon} size={44} showTitle={false} />
                  <strong>{a.title}</strong>
                  <small>{a.detail}</small>
                  <small>{a.earned ? 'Obtenu' : 'Non obtenu'}</small>
                </div>
              ))}
            </div>
          </section>
        </>
      )}
      {currentTab === 'Programme' && (
        <section>
          <h2 className="section-title section-title-blue">
            <Glyph name="calendar" /> Programme
          </h2>
          {data.hide_future_weeks && visibleThrough < event.ends_on && (
            <p className="notice">
              Les semaines à venir seront dévoilées automatiquement chaque lundi.
            </p>
          )}
          {weeks.length ? (
            <div className="program-all-weeks">
              {weeks.map((week) => (
                <ProgramWeekPanel key={week.week} {...weekPanelProps} {...week} />
              ))}
            </div>
          ) : (
            <p className="sub">Aucune semaine disponible pour le moment.</p>
          )}
        </section>
      )}
      {currentTab === 'Activités' && (
        <section>
          <h2 className="section-title section-title-blue">
            <Glyph name="activity" /> Mes activités
          </h2>
          {available.length > 0 && (
            <form
              onSubmit={(e) => {
                e.preventDefault()
                if (selected) void mutate(selected)
              }}
            >
              <label>
                Séance
                <select
                  required
                  value={selected && canLog(selected) ? selected.id : ''}
                  disabled={busy}
                  onChange={(e) => {
                    const s = available.find((x) => x.id === e.target.value)
                    if (s) chooseActivity(s)
                    else {
                      setActivityId('')
                      setQuantity('')
                    }
                  }}
                >
                  <option value="">Sélectionner une séance</option>
                  {available.map((s) => (
                    <option key={s.id} value={s.id}>
                      {dateLabel(s.session_date)} · {s.title}
                      {s.quantity != null ? ' (déclarée)' : ''}
                    </option>
                  ))}
                </select>
              </label>
              {selected && canLog(selected) && (
                <>
                  <SessionDetails session={selected} today={data.today} />
                  <label>
                    Quantité réellement réalisée ({selected.unit})
                    <input
                      type="number"
                      step="any"
                      min="0.000001"
                      max="1000000"
                      required
                      value={quantity}
                      disabled={busy}
                      onChange={(e) => setQuantity(e.target.value)}
                    />
                  </label>
                  {selected.quantity == null && (
                    <DeclarationTargets
                      selection={declarationTargets}
                      originName={event.name}
                      disabled={busy}
                    />
                  )}
                  <button
                    disabled={busy || (selected.quantity == null && declarationTargets.loading)}
                  >
                    {busy
                      ? 'Enregistrement en cours…'
                      : selected.quantity != null
                        ? 'Enregistrer la modification'
                        : 'Déclarer l’activité'}
                  </button>
                </>
              )}
            </form>
          )}
          {!available.length && <p className="sub">Aucune séance déclarable pour le moment.</p>}
          <h3>Historique</h3>
          <div className="program-activity-list">
            {sessions
              .filter((s) => s.quantity != null)
              .slice()
              .reverse()
              .map((s) => (
                <article key={s.id}>
                  <div>
                    <strong>{s.title}</strong>
                    <small>
                      {dateLabel(s.session_date)} · {qty(s.quantity)} {s.unit} ·{' '}
                      {percent((sessionProgress(s) ?? 0) * 100)}
                    </small>
                  </div>
                  {canLog(s) && (
                    <div className="admin-actions">
                      <button
                        type="button"
                        className="outline"
                        disabled={busy}
                        onClick={() => chooseActivity(s)}
                      >
                        Modifier
                      </button>
                      <button
                        type="button"
                        className="outline danger"
                        disabled={busy}
                        onClick={() => {
                          if (confirm('Supprimer cette déclaration?')) void mutate(s, true)
                        }}
                      >
                        Supprimer
                      </button>
                    </div>
                  )}
                </article>
              ))}
          </div>
          <button
            type="button"
            className="outline"
            disabled={read.loading}
            onClick={async () => {
              try {
                const { downloadWorkbook } = await import('./program-xlsx.mjs')
                downloadWorkbook('mon-programme', [
                  {
                    name: 'Programme',
                    rows: [programColumns, ...sessions.map((s) => sessionRow(s, false))]
                  },
                  {
                    name: 'Mes activités',
                    rows: [
                      [
                        'Date',
                        'Séance',
                        'Sport',
                        'Quantité',
                        'Unité',
                        'Objectif',
                        'Réalisation (%)'
                      ],
                      ...sessions
                        .filter((s) => s.quantity != null)
                        .map((s) => [
                          s.session_date,
                          s.title,
                          s.sport,
                          s.quantity!,
                          s.unit,
                          s.target ?? '',
                          100 * (sessionProgress(s) ?? 0)
                        ])
                    ]
                  }
                ])
              } catch (e) {
                setError(err(e))
              }
            }}
          >
            Exporter mon suivi Excel
          </button>
        </section>
      )}
      {currentTab === 'Classements' && data.ranking_enabled && (
        <section>
          <h2 className="section-title section-title-blue">
            <Glyph name="trophy" /> Classement d’assiduité
          </h2>
          <p className="sub">
            Tous les inscrits ont le même nombre de séances de référence, y compris celles prévues
            avant une inscription tardive. Aucun point supplémentaire au-delà de 100 %.
          </p>
          <ProgramRankingTable ranking={data.ranking} userId={userId} />
        </section>
      )}
    </div>
  )
}
