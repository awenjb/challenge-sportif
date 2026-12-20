// Catalogue public, cartes d’édition et parcours d’invitation vers les événements.
import { useEffect, useState, useRef } from 'react'
import { effectiveEventTheme } from './seasonal-theme.mjs'
import type { ReactNode } from 'react'
import { db } from './supabase'
import { EventRegulation } from './EventRegulation'
import { Medal, MedalPicker } from './SuccessMedal'
import { Glyph, Progress } from './ui'
import SportRecap from './SportRecap'
import {
  formatEventDates,
  eventProgress,
  eventFilter,
  sortPortalEvents,
  canPreviewClosedEvent,
  portalStatsIds,
  eventKind,
  eventKinds,
  groupEventKinds
} from './portal-utils.mjs'
import { eventLifecycle } from './event-status.mjs'
import type { EventKindFilter } from './portal-utils.mjs'
import { readWithTimeout } from './read-timeout.mjs'
import { eventLink, validEventCode } from './event-invite.mjs'
import type { EventInvitation } from './event-invite.mjs'
export type EventCard = {
  id: string
  name: string
  event_type?: 'challenge' | 'program'
  program_ranking_enabled?: boolean
  description?: string
  has_regulation?: boolean
  starts_on: string
  ends_on: string
  status: string
  archived?: boolean
  access_mode?: 'public' | 'private'
  listed?: boolean
  outsider_preview?: boolean
  registration_open?: boolean
  enrolled?: boolean
  participant_count?: number
  emblem?: string
  visual_theme?: string
  visual_style?: string
  motto?: string
}
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
type PortalStat = {
  points: number | null
  rank: number | null
  team_rank: number | null
  team_name: string | null
}
const num = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 })
const rank = (v: number | null | undefined) =>
  v == null ? '–' : v === 1 ? '1er' : num.format(v) + 'e'
function usePortalStats(ids: string, enabled: boolean, revision: number) {
  const [result, setResult] = useState<{
    key: string
    stats: Record<string, PortalStat>
    error: string
  } | null>(null)
  const [retry, setRetry] = useState(0)
  const key = enabled && ids ? JSON.stringify([ids, revision, retry]) : ''
  useEffect(() => {
    if (!key || !db) return
    const c = new AbortController()
    async function load() {
      try {
        const { data, error } = await readWithTimeout(
          db!.rpc('my_portal_stats', { p_event_ids: ids.split(',') }),
          20000,
          c.signal
        )
        if (error) throw error
        if (!c.signal.aborted) setResult({ key, stats: data ?? {}, error: '' })
      } catch (e) {
        if (!c.signal.aborted) setResult({ key, stats: {}, error: err(e) })
      }
    }
    void load()
    return () => c.abort()
  }, [key, ids])
  const current = key && result?.key === key ? result : null
  return {
    stats: current?.stats ?? {},
    loading: !!key && !current,
    error: current?.error ?? '',
    retry: () => setRetry((v) => v + 1)
  }
}
export function EventPortal({
  calendarDate,
  mine,
  onOpen,
  onInvite,
  revision,
  connected,
  beforeFinished,
  contextLoading = false,
  contextError = '',
  onContextRetry
}: {
  calendarDate: string
  mine: EventCard[]
  connected: boolean
  contextLoading?: boolean
  contextError?: string
  onContextRetry?: () => void
  beforeFinished?: ReactNode
  onOpen: (id: string) => void
  onInvite: (invitation: EventInvitation) => void
  revision: number
}) {
  const [catalog, setCatalog] = useState<EventCard[]>([])
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(true)
  const [code, setCode] = useState('')
  const [retry, R] = useState(0)
  const [filter, setFilter] = useState('all')
  const [kindFilter, setKindFilter] = useState<EventKindFilter>('all')
  const [codeOpen, setCodeOpen] = useState(false)
  const [historyOpen, setHistoryOpen] = useState(false)
  const codeInput = useRef<HTMLInputElement>(null)
  useEffect(() => {
    if (codeOpen) codeInput.current?.focus()
  }, [codeOpen])
  useEffect(() => {
    const c = new AbortController()
    setLoading(true)
    setError('')
    async function load() {
      try {
        if (!db) return
        const { data, error } = await readWithTimeout(db.rpc('event_catalog'), 20000, c.signal)
        if (error) throw error
        if (!c.signal.aborted) setCatalog((data ?? []) as EventCard[])
      } catch (e) {
        if (!c.signal.aborted) setError(err(e))
      } finally {
        if (!c.signal.aborted) setLoading(false)
      }
    }
    void load()
    return () => c.abort()
  }, [revision, retry])
  const now = calendarDate
  const finished = (e: EventCard) => eventLifecycle(e, now).style === 'closed'
  const current = sortPortalEvents(
      mine.filter((e) => !finished(e)),
      now
    ),
    history = sortPortalEvents(mine.filter(finished), now)
  const statsEnabled = !!db && connected && !contextLoading && !contextError
  const activeStats = usePortalStats(
    portalStatsIds(current.filter((e) => e.event_type !== 'program')),
    statsEnabled,
    revision
  )
  const historyStats = usePortalStats(
    portalStatsIds(history.filter((e) => e.event_type !== 'program')),
    statsEnabled && historyOpen,
    revision
  )
  const contextPending = connected && (contextLoading || !!contextError)
  const myIds = new Set(mine.map((e) => e.id)),
    counts = new Map(catalog.map((e) => [e.id, e.participant_count]))
  const discover = sortPortalEvents(
    catalog.filter((e) => !myIds.has(e.id)),
    now
  ).filter((e) => eventFilter(e, now, filter))
  const discoverGroups = groupEventKinds(discover, kindFilter)
  const showCode = () => {
    setCodeOpen(true)
    if (codeOpen) codeInput.current?.focus()
  }
  function card(e: EventCard, own = false) {
    const status = eventLifecycle(e, now),
      count = counts.get(e.id) ?? e.participant_count,
      result = finished(e) ? historyStats : activeStats,
      stat = result.stats[e.id],
      progress = eventProgress(e, now),
      kind = eventKinds.find((item) => item.type === eventKind(e))!,
      isProgram = kind.type === 'program'
    return (
      <article
        className={'event-portal-card event-theme-scope' + (own ? ' personal-event-card' : '')}
        key={e.id}
        data-event-kind={kind.type}
        data-event-theme={effectiveEventTheme(e.visual_theme, now)}
        data-event-style={e.visual_style ?? 'standard'}
      >
        <div className="event-card-kind-row">
          <span className="event-kind-label" data-event-kind={kind.type}>
            <Glyph name={kind.icon} size={15} /> {isProgram ? 'Programme' : 'Challenge'}
          </span>
          <span className={'status-chip event-status ' + status.style}>
            <span className="status-dot" />
            {status.label}
          </span>
        </div>
        <div className="event-card-heading">
          <Medal icon={e.emblem ?? 'trophy:neutral'} size={48} showTitle={false} />
          <div className="event-card-title">
            <h3>{e.name}</h3>
          </div>
        </div>
        {e.motto && <p className="event-motto">{e.motto}</p>}
        <p className="portal-event-date">{formatEventDates(e.starts_on, e.ends_on)}</p>
        <div className="event-card-meta">
          <div className="event-participant-count">
            <Glyph name="team" size={17} />
            <span>
              {count == null
                ? 'Nombre de participants indisponible'
                : num.format(count) + ' participant' + (count === 1 ? '' : 's')}
            </span>
          </div>
          <small>{e.access_mode === 'private' ? 'Privé' : 'Public'}</small>
        </div>
        {e.description && !own && <p className="event-description">{e.description}</p>}
        {!own &&
          e.has_regulation &&
          e.access_mode !== 'private' &&
          e.outsider_preview !== false && (
            <EventRegulation
              key={e.id}
              id={e.id}
              revision={revision}
              label={isProgram ? 'Règlement du programme' : undefined}
            />
          )}
        {own && (
          <>
            {e.event_type !== 'program' && (
              <div
                className="portal-card-stats"
                aria-label="Mes résultats"
                aria-busy={result.loading}
              >
                <div>
                  <small>Mes points</small>
                  <strong>{stat?.points != null ? num.format(stat.points) : '–'}</strong>
                </div>
                <div>
                  <small>Classement</small>
                  <strong>{rank(stat?.rank)}</strong>
                </div>
                <div>
                  <small>Mon équipe</small>
                  <strong>{rank(stat?.team_rank)}</strong>
                  {stat?.team_name && (
                    <small className="portal-team-name" title={stat.team_name}>
                      {stat.team_name}
                    </small>
                  )}
                </div>
              </div>
            )}
            {progress && !progress.finished && (
              <div className="portal-event-progress">
                <div>
                  <small>
                    {e.event_type === 'program'
                      ? 'Progression calendaire du programme'
                      : 'Progression du challenge'}
                  </small>
                  <small>
                    {progress.day === 0
                      ? 'À venir'
                      : 'Jour ' + progress.day + ' / ' + progress.total}
                  </small>
                </div>
                <Progress
                  value={progress.day}
                  limit={progress.total}
                  label={
                    isProgram
                      ? 'Progression calendaire du programme'
                      : 'Progression calendaire du challenge'
                  }
                />
              </div>
            )}
          </>
        )}
        <div className="event-card-actions">
          {own ? (
            <>
              <button type="button" onClick={() => onOpen(e.id)}>
                <Glyph name={kind.icon} size={17} />
                {isProgram ? 'Accéder au programme' : 'Accéder au challenge'}
              </button>
              {finished(e) && e.status !== 'draft' && e.event_type !== 'program' && (
                <SportRecap event={e} final defaultOpen={false} revision={revision} />
              )}
            </>
          ) : finished(e) || e.registration_open === false ? (
            <>
              <p className="sub">Inscriptions fermées</p>
              {connected && canPreviewClosedEvent(e) && (
                <button type="button" className="outline" onClick={() => onOpen(e.id)}>
                  {isProgram ? 'Voir le programme' : 'Voir le challenge'}
                </button>
              )}
            </>
          ) : e.access_mode === 'private' ? (
            <button type="button" className="outline" onClick={showCode}>
              Rejoindre avec un code
            </button>
          ) : (
            <button
              type="button"
              className="outline"
              onClick={() => onInvite({ event: e.id, code: null })}
            >
              {isProgram ? 'Découvrir le programme' : 'Découvrir le challenge'}
            </button>
          )}
        </div>
      </article>
    )
  }
  // A grouped list remains readable even with a mixture of active and future events.
  function groupedCards(groups: ReturnType<typeof groupEventKinds<EventCard>>, own = false) {
    return (
      <div
        className="portal-kind-groups"
        data-balanced={groups.length === 2 && groups.every((group) => group.events.length === 1)}
      >
        {groups.map((group) => (
          <div className="portal-kind-group" key={group.type}>
            <h3 className="portal-kind-heading" data-event-kind={group.type}>
              <Glyph name={group.icon} size={20} /> {group.label}
            </h3>
            <div className="event-card-grid">{group.events.map((event) => card(event, own))}</div>
          </div>
        ))}
      </div>
    )
  }
  return (
    <div className="event-portal portal-v092">
      {connected && (
        <section className="portal-section">
          <h2>Mes événements</h2>
          {contextLoading ? (
            <p role="status">Chargement de tes événements…</p>
          ) : contextError ? (
            <p role="alert">
              {contextError}{' '}
              <button type="button" className="link" onClick={onContextRetry}>
                Réessayer
              </button>
            </p>
          ) : current.length ? (
            groupedCards(groupEventKinds(current), true)
          ) : (
            <p className="sub">Tu ne participes à aucun événement en cours ou à venir.</p>
          )}
          {activeStats.loading && (
            <p className="sub" role="status">
              Actualisation de tes résultats…
            </p>
          )}
          {activeStats.error && (
            <p className="sub" role="status">
              Résultats momentanément indisponibles.{' '}
              <button type="button" className="link" onClick={activeStats.retry}>
                Réessayer
              </button>
            </p>
          )}
        </section>
      )}
      <section className="portal-section" id="discover-events">
        <div className="portal-section-title">
          <h2>Découvrir les événements</h2>
          <button
            type="button"
            className="outline portal-code-toggle"
            aria-expanded={codeOpen}
            aria-controls="portal-code-panel"
            onClick={() => setCodeOpen((v) => !v)}
          >
            {codeOpen ? 'Fermer le formulaire' : 'Rejoindre avec un code'}
          </button>
        </div>
        <div id="portal-code-panel" hidden={!codeOpen}>
          {codeOpen && (
            <form
              className="event-code-form"
              onSubmit={(e) => {
                e.preventDefault()
                if (validEventCode(code)) onInvite({ event: null, code: code.trim().toLowerCase() })
              }}
            >
              <label>
                Code d’invitation
                <input
                  ref={codeInput}
                  value={code}
                  onChange={(e) => setCode(e.target.value)}
                  placeholder="Code de l’événement"
                  autoComplete="off"
                />
              </label>
              <button disabled={!validEventCode(code)}>Continuer</button>
            </form>
          )}
        </div>
        <div className="portal-kind-filter" role="group" aria-label="Type d’événement">
          <button
            type="button"
            className="outline"
            aria-pressed={kindFilter === 'all'}
            aria-label="Tous les événements"
            onClick={() => setKindFilter('all')}
          >
            <Glyph name="rules" size={19} />
            <span>Tous</span>
          </button>
          {eventKinds.map((kind) => (
            <button
              type="button"
              className="outline"
              key={kind.type}
              data-event-kind={kind.type}
              aria-pressed={kindFilter === kind.type}
              aria-label={kind.label}
              onClick={() => setKindFilter(kind.type)}
            >
              <Glyph name={kind.icon} size={19} />
              <span>{kind.type === 'challenge' ? 'Challenges' : 'Programmes'}</span>
            </button>
          ))}
        </div>
        <div className="portal-filters" role="group" aria-label="Filtrer par statut">
          {[
            ['all', 'Tous les statuts'],
            ['active', 'En cours'],
            ['upcoming', 'À venir'],
            ['closed', 'Clôturés']
          ].map(([value, label]) => (
            <button
              type="button"
              className={'outline' + (filter === value ? ' selected' : '')}
              aria-pressed={filter === value}
              key={value}
              onClick={() => setFilter(value)}
            >
              {label}
            </button>
          ))}
        </div>
        {loading || (contextLoading && connected) ? (
          <p role="status">Chargement des événements…</p>
        ) : contextPending ? (
          <p role="status">
            Impossible de distinguer tes inscriptions des autres événements.{' '}
            <button type="button" className="link" onClick={onContextRetry}>
              Réessayer
            </button>
          </p>
        ) : error ? (
          <p role="alert">
            {error}{' '}
            <button type="button" className="link" onClick={() => R((v) => v + 1)}>
              Réessayer
            </button>
          </p>
        ) : discoverGroups.length ? (
          groupedCards(discoverGroups)
        ) : (
          <p className="sub">
            {kindFilter === 'program'
              ? 'Aucun programme d’entraînement dans cette catégorie.'
              : kindFilter === 'challenge'
                ? 'Aucun challenge sportif dans cette catégorie.'
                : filter === 'all'
                  ? 'Aucun nouvel événement répertorié.'
                  : 'Aucun événement dans cette catégorie.'}
          </p>
        )}
      </section>
      {beforeFinished && <div className="event-video-wrap">{beforeFinished}</div>}
      {connected && !contextPending && history.length > 0 && (
        <section className="portal-section portal-history">
          <button
            type="button"
            className="portal-history-toggle"
            aria-expanded={historyOpen}
            aria-controls="portal-history-list"
            onClick={() => setHistoryOpen((v) => !v)}
          >
            <span>
              Mes événements terminés <small>({history.length})</small>
            </span>
            <span aria-hidden="true">{historyOpen ? '−' : '+'}</span>
          </button>
          <div id="portal-history-list" hidden={!historyOpen}>
            {historyOpen && (
              <>
                {historyStats.loading && (
                  <p className="sub" role="status">
                    Chargement de tes anciens résultats…
                  </p>
                )}
                {historyStats.error && (
                  <p className="sub" role="status">
                    Résultats momentanément indisponibles.{' '}
                    <button type="button" className="link" onClick={historyStats.retry}>
                      Réessayer
                    </button>
                  </p>
                )}
                {groupedCards(groupEventKinds(history), true)}
              </>
            )}
          </div>
        </section>
      )}
    </div>
  )
}
type Preview = EventCard & {
  enrolled: boolean
  max_team_size?: number | null
  team_scoring?: string
  preview_rules?: {
    label: string
    unit: string
    units_per_point: number
    full_rate_limit: number | null
    excess_rate: number
  }[]
}
export function EventInviteClaim({
  calendarDate,
  invitation,
  onDismiss,
  onJoined,
  onExisting
}: {
  calendarDate: string
  invitation: EventInvitation
  onDismiss: () => void
  onJoined: (id: string) => Promise<void>
  onExisting: (id: string, signal: AbortSignal) => Promise<void>
}) {
  const [data, setData] = useState<Preview | null>(null)
  const [error, E] = useState('')
  const [loading, L] = useState(true)
  const [busy, setBusy] = useState(false)
  const [retry, R] = useState(0)
  const joining = useRef(false)
  useEffect(() => {
    const c = new AbortController()
    L(true)
    E('')
    setData(null)
    async function load() {
      try {
        if (!db) throw Error('Supabase non configuré')
        const { data, error } = await readWithTimeout(
          db.rpc('event_invitation_preview', {
            p_event: invitation.event,
            p_code: invitation.code
          }),
          20000,
          c.signal
        )
        if (error) throw error
        if (!data) throw Error('Invitation invalide ou inscriptions fermées.')
        if (c.signal.aborted) return
        const preview = data as Preview
        if (preview.enrolled) {
          await onExisting(preview.id, c.signal)
          return
        }
        setData(preview)
      } catch (e) {
        if (!c.signal.aborted) E(err(e))
      } finally {
        if (!c.signal.aborted) L(false)
      }
    }
    void load()
    return () => c.abort()
  }, [invitation.event, invitation.code, retry])
  async function join() {
    if (!db || joining.current || !data) return
    joining.current = true
    setBusy(true)
    E('')
    try {
      const { data: id, error } = await db.rpc('accept_event_invitation', {
        p_event: invitation.event,
        p_code: invitation.code
      })
      if (error) throw error
      await onJoined(String(id))
    } catch (e) {
      E(err(e))
    } finally {
      joining.current = false
      setBusy(false)
    }
  }
  return (
    <section
      className={'team-invitation-notice' + (data ? ' event-theme-scope' : '')}
      data-event-theme={data ? effectiveEventTheme(data.visual_theme, calendarDate) : undefined}
      data-event-style={data ? (data.visual_style ?? 'standard') : undefined}
    >
      <h2>Invitation à un événement</h2>
      {loading ? (
        <p role="status">Vérification de l’invitation…</p>
      ) : (
        data && (
          <>
            <div
              className="event-identity-preview"
              data-event-theme={effectiveEventTheme(data.visual_theme, calendarDate)}
              data-event-style={data.visual_style ?? 'standard'}
            >
              <Medal icon={data.emblem ?? 'trophy:neutral'} size={56} showTitle={false} />
              <h3>{data.name}</h3>
              {data.motto && <p>{data.motto}</p>}
            </div>
            <p>{formatEventDates(data.starts_on, data.ends_on)}</p>
            <p>{data.description}</p>
            {data.has_regulation && (
              <EventRegulation key={data.id} id={data.id} code={invitation.code} />
            )}
            <p className="sub">
              {data.event_type === 'program' ? (
                'Programme d’entraînement commun · ' +
                (data.program_ranking_enabled
                  ? 'Classement d’assiduité'
                  : 'Suivi individuel uniquement')
              ) : (
                <>
                  Équipes : {data.max_team_size ?? 'taille libre'} · Classement :{' '}
                  {data.team_scoring === 'average' ? 'moyenne' : 'somme'}
                </>
              )}
            </p>
            {!!data.preview_rules?.length && (
              <details>
                <summary>Activités et aperçu des barèmes ({data.preview_rules.length})</summary>
                <ul>
                  {data.preview_rules.map((r) => (
                    <li key={r.label}>
                      {r.label} : {num.format(r.units_per_point)} {r.unit} / pt
                      {r.full_rate_limit != null
                        ? ' · quota ' + num.format(r.full_rate_limit) + ' ' + r.unit
                        : ''}
                    </li>
                  ))}
                </ul>
              </details>
            )}
            <button disabled={busy} onClick={() => void join()}>
              Confirmer mon inscription
            </button>
          </>
        )
      )}
      {error && (
        <p role="alert">
          {error}{' '}
          <button className="link" disabled={busy} onClick={() => R((v) => v + 1)}>
            Réessayer
          </button>
        </p>
      )}
      <button className="link" disabled={busy} onClick={onDismiss}>
        Fermer
      </button>
    </section>
  )
}
export function EventAccessEditor({
  event,
  onSaved
}: {
  event: EventCard
  onSaved: () => Promise<void>
}) {
  const [mode, setMode] = useState(event.access_mode ?? 'public')
  const [listed, setListed] = useState(event.listed !== false)
  const [preview, setPreview] = useState(event.outsider_preview !== false)
  const [registration, setRegistration] = useState(event.registration_open !== false)
  const [code, C] = useState('')
  const [busy, B] = useState(false)
  const [error, E] = useState('')
  const [message, setMessage] = useState('')
  const [qr, setQr] = useState('')
  useEffect(() => {
    const c = new AbortController()
    if (!db) return
    void readWithTimeout(db.rpc('admin_event_access', { p_challenge: event.id }), 20000, c.signal)
      .then(({ data, error }) => {
        if (c.signal.aborted) return
        if (error) E(err(error))
        else C(data?.code ?? '')
      })
      .catch((e) => {
        if (!c.signal.aborted) E(err(e))
      })
    return () => c.abort()
  }, [event.id, event.access_mode])
  async function save(rotate = false) {
    if (!db || busy) return
    B(true)
    E('')
    setMessage('')
    ++qrGeneration.current
    setQr('')
    try {
      const { data, error } = await db.rpc('admin_configure_event_access', {
        p_challenge: event.id,
        p_mode: mode,
        p_listed: listed,
        p_preview: preview,
        p_registration: registration,
        p_rotate: rotate
      })
      if (error) throw error
      C(data?.code ?? '')
      setQr('')
      setMessage('Paramètres enregistrés.')
      await onSaved()
    } catch (e) {
      E(err(e))
    } finally {
      B(false)
    }
  }
  const link = eventLink(
    window.location.href,
    event.id,
    event.access_mode === 'private' ? code : null
  )
  const qrGeneration = useRef(0)
  const latestLink = useRef(link)
  latestLink.current = link
  useEffect(() => {
    ++qrGeneration.current
    setQr('')
  }, [link])
  useEffect(() => {
    if (!message) return
    const timer = window.setTimeout(() => setMessage(''), 5000)
    return () => window.clearTimeout(timer)
  }, [message])
  return (
    <div className="event-access-editor">
      <h3>Accès et visibilité</h3>
      <label>
        Mode d’accès
        <select
          value={mode}
          disabled={busy}
          onChange={(e) => setMode(e.target.value as 'public' | 'private')}
        >
          <option value="public">Public - inscription libre</option>
          <option value="private">Privé - invitation obligatoire</option>
        </select>
      </label>
      <label className="check-label">
        <input type="checkbox" checked={listed} onChange={(e) => setListed(e.target.checked)} />{' '}
        Répertorier l’événement dans le catalogue
      </label>
      <label className="check-label">
        <input
          type="checkbox"
          disabled={mode === 'private'}
          checked={mode === 'public' && preview}
          onChange={(e) => setPreview(e.target.checked)}
        />{' '}
        {event.event_type === 'program'
          ? 'Autoriser la consultation du règlement par les non-inscrits (le calendrier et l’assiduité restent réservés aux inscrits)'
          : 'Autoriser l’accès aux résultats et barèmes publics (les onglets restent réservés aux inscrits)'}
      </label>
      <label className="check-label">
        <input
          type="checkbox"
          checked={registration}
          onChange={(e) => setRegistration(e.target.checked)}
        />{' '}
        Ouvrir les inscriptions
      </label>
      <button disabled={busy} onClick={() => void save()}>
        Enregistrer l’accès
      </button>
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
      {message && <p role="status">{message}</p>}
      {(event.access_mode !== 'private' || code) && (
        <>
          <label>
            Lien d’invitation
            <input readOnly value={link} onFocus={(e) => e.target.select()} />
          </label>
          {event.access_mode === 'private' && (
            <label>
              Code d’invitation
              <input readOnly value={code} onFocus={(e) => e.target.select()} />
            </label>
          )}
          <div className="admin-actions">
            <button
              type="button"
              className="outline"
              disabled={busy}
              onClick={async () => {
                try {
                  await navigator.clipboard.writeText(link)
                  setMessage('Lien copié.')
                } catch {
                  setMessage('Sélectionne le lien pour le copier.')
                }
              }}
            >
              Copier le lien
            </button>
            <button
              type="button"
              className="outline"
              disabled={busy}
              onClick={async () => {
                try {
                  if (qr) {
                    ++qrGeneration.current
                    setQr('')
                    return
                  }
                  const seq = ++qrGeneration.current
                  const { default: QRCode } = await import('qrcode')
                  const image = await QRCode.toDataURL(link, { width: 480, margin: 4 })
                  if (seq === qrGeneration.current && latestLink.current === link) setQr(image)
                } catch (e) {
                  E(err(e))
                }
              }}
            >
              {qr ? 'Masquer le QR code' : 'Afficher le QR code'}
            </button>
            {event.access_mode === 'private' && (
              <button
                className="outline"
                disabled={
                  busy ||
                  mode !== event.access_mode ||
                  listed !== (event.listed !== false) ||
                  registration !== (event.registration_open !== false)
                }
                onClick={() => {
                  if (confirm('Invalider les anciennes invitations?')) void save(true)
                }}
              >
                Régénérer le code
              </button>
            )}
          </div>
          {qr && (
            <div className="bonus-qr">
              <img src={qr} width={220} height={220} alt="QR code d’invitation à l’événement" />
              <a href={qr} download="invitation-evenement.png">
                Télécharger
              </a>
            </div>
          )}
        </>
      )}
    </div>
  )
}

export function EventEmblemEditor({
  event,
  onSaved
}: {
  event: EventCard
  onSaved: () => Promise<void>
}) {
  const [value, setValue] = useState(event.emblem ?? 'trophy:neutral')
  const [open, setOpen] = useState(false)
  const [busy, B] = useState(false)
  const [error, E] = useState('')
  async function save() {
    if (!db || busy) return
    B(true)
    E('')
    try {
      const { error } = await db.rpc('admin_set_event_emblem', {
        p_challenge: event.id,
        p_emblem: value
      })
      if (error) throw error
      await onSaved()
      setOpen(false)
    } catch (e) {
      E(err(e))
    } finally {
      B(false)
    }
  }
  return (
    <div className="event-access-editor">
      <div className="event-card-heading">
        <Medal icon={event.emblem ?? 'trophy:neutral'} size={48} />
        <h3>Logo de l’événement</h3>
        {!event.archived && (
          <button
            type="button"
            className="link"
            disabled={busy}
            aria-expanded={open}
            onClick={() => {
              setValue(event.emblem ?? 'trophy:neutral')
              setOpen((v) => !v)
            }}
          >
            {open ? 'Annuler' : 'Modifier'}
          </button>
        )}
      </div>
      {open && !event.archived && (
        <>
          <MedalPicker
            value={value}
            onChange={setValue}
            disabled={busy}
            legend="Icône de l’événement"
          />
          <button
            type="button"
            disabled={busy || value === (event.emblem ?? 'trophy:neutral')}
            onClick={() => void save()}
          >
            Enregistrer le logo
          </button>
        </>
      )}
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
    </div>
  )
}
