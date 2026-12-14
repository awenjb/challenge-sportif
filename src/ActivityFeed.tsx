// Fil paginé : annuler les lectures obsolètes et conserver les réactions locales pendant le rafraîchissement.
import { useEffect, useMemo, useState, useRef } from 'react'
import { relativeFeedTime } from './feed-time.mjs'
import { Glyph, SportIcon } from './ui'
import { Medal } from './SuccessMedal'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
type Reaction = 'flame' | 'clap' | 'strength'
type Reactions = { flame: number; clap: number; strength: number; mine: Reaction | null }
export type FeedEntry = {
  id: string
  kind: 'activity' | 'bonus' | 'team_bonus' | 'collective_bonus' | 'honor' | 'team_honor'
  user_id: string | null
  team_id: string | null
  actor: string
  label: string
  activity_date: string
  occurred_at: string | null
  quantity: number | null
  unit: string | null
  points: number | null
  icon: string | null
  quota_reached?: boolean
  reactions?: Reactions
}
type Cursor = { at: string; id: string }
type Page = { rows: FeedEntry[]; next: Cursor | null }
const numberFormat = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 })
const fmt = (n: number) => numberFormat.format(n)
const initials = (name: string) =>
  name
    .trim()
    .split(/\s+/)
    .slice(0, 2)
    .map((s) => Array.from(s)[0] ?? '')
    .join('')
    .toLocaleUpperCase('fr-CA') || '?'
type ReactionPerson = { user_id: string; name: string; reaction: Reaction }
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
const reactionOptions: { key: Reaction; emoji: string; label: string }[] = [
  { key: 'flame', emoji: '🔥', label: 'En feu' },
  { key: 'clap', emoji: '👏', label: 'Bravo' },
  { key: 'strength', emoji: '💪', label: 'Force' }
]
function ReactionPeople({
  cid,
  entry,
  onProfile
}: {
  cid: string
  entry: FeedEntry
  onProfile: (id: string) => void
}) {
  const [open, setOpen] = useState(false)
  const [people, setPeople] = useState<ReactionPerson[]>([])
  const [more, setMore] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [offset, setOffset] = useState(0)
  const [retry, setRetry] = useState(0)
  useEffect(() => {
    if (!open || !db) return
    const c = new AbortController()
    setBusy(true)
    setError('')
    void readWithTimeout(
      db.rpc('feed_reaction_people', { p_challenge: cid, p_entry: entry.id, p_offset: offset }),
      20000,
      c.signal
    )
      .then(({ data, error }) => {
        if (c.signal.aborted) return
        if (error) throw error
        const list = data as ReactionPerson[]
        setPeople((old) =>
          offset
            ? [...old, ...list.slice(0, 50)].filter(
                (p, i, all) => all.findIndex((x) => x.user_id === p.user_id) === i
              )
            : list.slice(0, 50)
        )
        setMore(list.length > 50)
      })
      .catch((e) => {
        if (!c.signal.aborted) setError(err(e))
      })
      .finally(() => {
        if (!c.signal.aborted) setBusy(false)
      })
    return () => c.abort()
  }, [open, cid, entry.id, offset, retry])
  return (
    <div className="feed-reaction-people">
      <button
        type="button"
        className="link"
        aria-expanded={open}
        onClick={() => {
          if (!open) {
            setOffset(0)
            setPeople([])
            setMore(false)
          }
          setOpen((v) => !v)
        }}
      >
        {open ? 'Masquer les réactions' : 'Voir les réactions'}
      </button>
      {open && (
        <div>
          {people.map((p) => (
            <button
              type="button"
              className="link"
              key={p.user_id}
              onClick={() => onProfile(p.user_id)}
            >
              {reactionOptions.find((r) => r.key === p.reaction)?.emoji} {p.name}
            </button>
          ))}
          {busy ? (
            <small role="status">Chargement…</small>
          ) : error ? (
            <small role="alert">
              {error}{' '}
              <button type="button" className="link" onClick={() => setRetry((v) => v + 1)}>
                Réessayer
              </button>
            </small>
          ) : more ? (
            <button type="button" className="link" onClick={() => setOffset((v) => v + 50)}>
              Voir plus
            </button>
          ) : !people.length ? (
            <small>Aucune réaction.</small>
          ) : null}
        </div>
      )}
    </div>
  )
}
export default function ActivityFeed({
  cid,
  rows,
  userId,
  loading,
  error,
  onRetry,
  onProfile,
  onTeam,
  revision,
  archived = false
}: {
  cid: string
  rows: FeedEntry[] | undefined
  userId: string
  loading: boolean
  error: boolean
  onRetry: () => void
  onProfile: (id: string) => void
  onTeam: (id: string) => void
  revision: number
  archived?: boolean
}) {
  const [now, setNow] = useState(Date.now)
  const [expanded, setExpanded] = useState(true)
  const [filter, setFilter] = useState('all')
  const [items, setItems] = useState<FeedEntry[]>([])
  const [cursor, setCursor] = useState<Cursor | null>(null)
  const [pending, setPending] = useState(false)
  const [fault, setFault] = useState('')
  const [retry, Retry] = useState(0)
  const [overrides, setOverrides] = useState<Record<string, Reactions>>({})
  const [reacting, setReacting] = useState<string[]>([])
  const request = useRef<AbortController | null>(null)
  const writeLock = useRef(new Set<string>())
  const writeVersion = useRef(0)
  const lastWrite = useRef(new Map<string, number>())
  const [loadedFilter, setLoadedFilter] = useState('')
  const entries = useMemo(() => {
    if (expanded) return loadedFilter === filter ? items : []
    const seen = new Set<string>()
    let activities = 0,
      rewards = 0
    return (rows ?? []).filter((e) => {
      if (seen.has(e.id)) return false
      if (e.kind === 'activity') {
        if (activities >= 6) return false
        activities++
      } else if (['honor', 'team_honor', 'team_bonus', 'collective_bonus'].includes(e.kind)) {
        if (rewards >= 2) return false
        rewards++
      } else return false
      seen.add(e.id)
      return true
    })
  }, [rows, expanded, items, loadedFilter, filter])
  useEffect(() => {
    const update = () => {
      if (!document.hidden) setNow(Date.now())
    }
    const timer = window.setInterval(update, 30000)
    document.addEventListener('visibilitychange', update)
    return () => {
      window.clearInterval(timer)
      document.removeEventListener('visibilitychange', update)
    }
  }, [])
  useEffect(() => {
    if (!expanded)
      setOverrides((old) =>
        Object.fromEntries(
          Object.entries(old).filter(
            ([id]) => writeLock.current.has(id) || !rows?.some((e) => e.id === id)
          )
        )
      )
  }, [rows, expanded])
  async function load(after: Cursor | null) {
    if (!db) return
    request.current?.abort()
    const c = new AbortController()
    request.current = c
    const version = writeVersion.current
    setPending(true)
    setFault('')
    try {
      const { data, error } = await readWithTimeout(
        db.rpc('event_feed_page', {
          p_challenge: cid,
          p_filter: filter,
          p_before: after?.at ?? null,
          p_before_id: after?.id ?? null,
          p_limit: 12
        }),
        20000,
        c.signal
      )
      if (error) throw error
      if (c.signal.aborted) return
      const page = data as Page
      setOverrides((old) => ({
        ...old,
        ...Object.fromEntries(
          page.rows
            .filter(
              (x) =>
                x.reactions &&
                !writeLock.current.has(x.id) &&
                (lastWrite.current.get(x.id) ?? 0) <= version
            )
            .map((x) => [x.id, x.reactions!])
        )
      }))
      setItems((old) => {
        const seen = new Set(after ? old.map((x) => x.id) : [])
        const unique = page.rows.filter((x) => {
          if (seen.has(x.id)) return false
          seen.add(x.id)
          return true
        })
        return after ? [...old, ...unique] : unique
      })
      setLoadedFilter(filter)
      setCursor(page.next)
    } catch (e) {
      if (!c.signal.aborted) setFault(err(e))
    } finally {
      if (!c.signal.aborted) setPending(false)
    }
  }
  useEffect(() => {
    if (!expanded) {
      request.current?.abort()
      setPending(false)
      setFault('')
      return
    }
    setItems([])
    setCursor(null)
    void load(null)
    return () => request.current?.abort()
  }, [expanded, filter, cid, revision, retry])
  async function react(e: FeedEntry, key: Reaction) {
    if (!db || archived || writeLock.current.has(e.id)) return
    const state = overrides[e.id] ?? e.reactions
    writeLock.current.add(e.id)
    lastWrite.current.set(e.id, ++writeVersion.current)
    setReacting((old) => [...old, e.id])
    setFault('')
    try {
      const { data, error } = await db.rpc('set_feed_reaction', {
        p_challenge: cid,
        p_entry: e.id,
        p_reaction: state?.mine === key ? null : key
      })
      if (error) throw error
      lastWrite.current.set(e.id, ++writeVersion.current)
      setOverrides((old) => ({ ...old, [e.id]: data as Reactions }))
    } catch (e) {
      setFault(err(e))
    } finally {
      writeLock.current.delete(e.id)
      setReacting((old) => old.filter((x) => x !== e.id))
    }
  }
  const isLoading = expanded
    ? (pending && !entries.length) || (!fault && loadedFilter !== filter)
    : loading
  return (
    <section className="activity-feed">
      <div className="section-heading">
        <h2 className="section-title section-title-green">
          <Glyph name="activity" />
          Actualité
        </h2>
        <button type="button" className="link" onClick={() => setExpanded((v) => !v)}>
          {expanded ? 'Vue rapide' : 'Toute l’actualité'}
        </button>
      </div>
      {expanded && (
        <div className="feed-filters" role="group" aria-label="Filtrer l’actualité">
          {[
            ['all', 'Tout'],
            ['team', 'Mon équipe'],
            ['success', 'Succès'],
            ['mine', 'Mes activités']
          ].map(([value, label]) => (
            <button
              type="button"
              key={value}
              className={filter === value ? 'selected' : 'outline'}
              aria-pressed={filter === value}
              onClick={() => setFilter(value)}
            >
              {label}
            </button>
          ))}
          <button
            type="button"
            className="link"
            onClick={() => Retry((v) => v + 1)}
            disabled={pending}
          >
            Actualiser
          </button>
        </div>
      )}
      {fault && (
        <p role="alert" className="admin-error">
          {fault}{' '}
          {expanded && (
            <button className="link" onClick={() => Retry((v) => v + 1)}>
              Réessayer
            </button>
          )}
        </p>
      )}
      {!expanded && error ? (
        <p role="status" className="sub">
          Impossible de charger l’actualité.{' '}
          <button type="button" className="link" onClick={onRetry}>
            Réessayer
          </button>
        </p>
      ) : isLoading ? (
        <p role="status" className="sub">
          Chargement de l’actualité…
        </p>
      ) : !expanded && rows === undefined ? (
        <p className="sub">L’actualité sera disponible après la mise à jour.</p>
      ) : !entries.length ? (
        <p className="sub">Rien de nouveau pour l’instant.</p>
      ) : (
        <ul className="success-list">
          {entries.map((e) => {
            const activity = e.kind === 'activity',
              honor = e.kind === 'honor' || e.kind === 'team_honor',
              team = !!e.team_id,
              reactions = overrides[e.id] ?? e.reactions
            return (
              <li key={e.id} className="success-row feed-row social-feed-row">
                {honor ? (
                  <Medal icon={e.icon ?? 'trophy'} size={42} />
                ) : (
                  <span className={'feed-icon' + (activity ? ' feed-sport' : ' feed-bonus')}>
                    {activity ? (
                      <SportIcon label={e.label} />
                    ) : (
                      <Glyph name={team || e.icon === 'team' ? 'team' : 'bolt'} size={22} />
                    )}
                  </span>
                )}
                <div className="success-detail">
                  <strong className="feed-actor">
                    <span className="feed-avatar" aria-hidden="true">
                      {initials(e.actor)}
                    </span>
                    {team ? (
                      <button type="button" className="link" onClick={() => onTeam(e.team_id!)}>
                        {e.actor}
                      </button>
                    ) : e.user_id ? (
                      <button type="button" className="link" onClick={() => onProfile(e.user_id!)}>
                        {e.user_id === userId ? 'Toi' : e.actor}
                      </button>
                    ) : (
                      e.actor
                    )}
                  </strong>
                  <span>
                    {activity
                      ? e.label + ' · ' + fmt(Number(e.quantity)) + ' ' + (e.unit ?? '')
                      : e.label}
                  </span>
                  {activity && e.quota_reached && (
                    <small className="feed-quota">Quota atteint !</small>
                  )}
                  <small>
                    {activity
                      ? 'Activité'
                      : honor
                        ? team
                          ? 'Succès d’équipe'
                          : 'Succès personnel'
                        : team
                          ? 'Challenge collectif réussi'
                          : 'Bonus obtenu'}{' '}
                    · {relativeFeedTime(e.occurred_at, e.activity_date, now)}
                  </small>
                  {reactions && (
                    <div className="feed-reactions" role="group" aria-label="Réactions">
                      {reactionOptions.map((r) => (
                        <button
                          type="button"
                          key={r.key}
                          className={reactions.mine === r.key ? 'selected' : 'outline'}
                          disabled={archived || reacting.includes(e.id)}
                          aria-label={r.label + ' : ' + reactions[r.key]}
                          aria-pressed={reactions.mine === r.key}
                          onClick={() => void react(e, r.key)}
                        >
                          {r.emoji} {reactions[r.key]}
                        </button>
                      ))}
                    </div>
                  )}
                  {reactions && reactions.flame + reactions.clap + reactions.strength > 0 && (
                    <ReactionPeople
                      key={
                        e.id +
                        '|' +
                        reactions.flame +
                        '|' +
                        reactions.clap +
                        '|' +
                        reactions.strength +
                        '|' +
                        reactions.mine
                      }
                      cid={cid}
                      entry={e}
                      onProfile={onProfile}
                    />
                  )}
                </div>
                {(!activity || e.points != null) && (
                  <strong className={'success-points' + (activity ? ' feed-activity-points' : '')}>
                    {honor
                      ? 'Obtenu'
                      : e.points != null
                        ? '+' +
                          fmt(Number(e.points)) +
                          ' pts' +
                          (e.kind === 'team_bonus' ? ' / membre' : '')
                        : 'Réussi'}
                  </strong>
                )}
              </li>
            )
          })}
        </ul>
      )}
      {expanded && loadedFilter === filter && cursor && (
        <button
          type="button"
          className="outline"
          disabled={pending}
          onClick={() => void load(cursor)}
        >
          {pending ? 'Chargement…' : 'Voir plus d’actualités'}
        </button>
      )}
    </section>
  )
}
