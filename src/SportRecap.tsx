import { useEffect, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
import { Glyph, SportIcon } from './ui'
import { Medal } from './SuccessMedal'
import { formatEventDates } from './portal-utils.mjs'
import { recapWeeks, recapDays, recapChange, recapSplit } from './recap-utils.mjs'
import ShareableRecap from './ShareableRecap'
import type { ShareEvent } from './ShareableRecap'
type EventInfo = ShareEvent
type Recap = {
  name: string
  starts_on: string
  ends_on: string
  from_day: string
  to_day: string
  week: string | null
  elapsed_days: number
  points: number
  rank: number | null
  participant_count: number
  team_rank: number | null
  team_name: string | null
  team_count: number
  sport_points: number
  bonus_points: number
  activities: number
  active_days: number
  sports_count: number
  success_count: number
  medals: { id: string; label: string; icon: string; scope: string }[]
  active_dates: string[]
  sports: {
    rule_id: string
    label: string
    unit: string
    quantity: number
    points: number
    activities: number
  }[]
  previous_points: number | null
  best_week: { monday: string; points: number } | null
  event_totals: {
    individual_points: number
    active_participants: number
    activities: number
  } | null
}
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
const rank = (n: number | null) => (n == null ? '–' : n === 1 ? '1er' : fmt(n) + 'e')
const signed = (n: number) => (n > 0 ? '+' : '') + fmt(n)
const weekDays = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim']
const today = () =>
  new Intl.DateTimeFormat('sv-SE', {
    timeZone: 'America/Toronto',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  }).format(new Date())
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
function Metric({ label, value, detail }: { label: string; value: string; detail?: string }) {
  return (
    <div>
      <small>{label}</small>
      <strong>{value}</strong>
      {detail && <small>{detail}</small>}
    </div>
  )
}
function PointSplit({ data }: { data: Recap }) {
  const sport = recapSplit(data.sport_points, data.bonus_points),
    empty = Number(data.sport_points) + Number(data.bonus_points) === 0
  return (
    <div className="recap-split">
      <h4>Répartition des points</h4>
      <div className="recap-split-track" aria-hidden="true">
        {!empty && (
          <>
            <span className="week-sport" style={{ width: sport + '%' }} />
            <span className="week-bonus" style={{ width: 100 - sport + '%' }} />
          </>
        )}
      </div>
      <div className="profile-week-legend">
        <span>
          <i className="week-sport" />
          Activités : {fmt(data.sport_points)} pts
        </span>
        <span>
          <i className="week-bonus" />
          Bonus : {fmt(data.bonus_points)} pts
        </span>
      </div>
    </div>
  )
}
function RecapMedals({ data }: { data: Recap }) {
  return data.medals.length ? (
    <div className="recap-medals">
      <h4>Succès obtenus</h4>
      <ul>
        {data.medals.map((m) => (
          <li key={m.id}>
            <Medal icon={m.icon} size={42} showTitle={false} />
            <small>{m.label}</small>
          </li>
        ))}
      </ul>
    </div>
  ) : null
}
function RecapBody({ data, final }: { data: Recap; final: boolean }) {
  const delta = recapChange(data.points, data.previous_points),
    max = Math.max(1, ...data.sports.map((s) => Number(s.points)))
  return (
    <div className="recap-content">
      {final ? (
        <div className="recap-final-hero">
          <Glyph name="trophy" size={30} />
          <small>MON BILAN SPORTIF</small>
          <h3>{data.name}</h3>
          <p>{formatEventDates(data.starts_on, data.ends_on)}</p>
          <strong>{fmt(data.points)} pts</strong>
          <span>
            {rank(data.rank)} sur {fmt(data.participant_count)} participant
            {data.participant_count === 1 ? '' : 's'}
          </span>
        </div>
      ) : (
        <p className="sub recap-period">{formatEventDates(data.from_day, data.to_day)}</p>
      )}
      <div className="recap-metrics">
        {!final && (
          <Metric
            label="Points obtenus"
            value={fmt(data.points) + ' pts'}
            detail={
              delta
                ? delta.percent === null
                  ? signed(delta.delta) + ' pts vs semaine précédente'
                  : signed(delta.percent) + ' % vs semaine précédente'
                : undefined
            }
          />
        )}
        {!final && (
          <Metric
            label="Classement hebdomadaire"
            value={rank(data.rank)}
            detail={'Sur ' + fmt(data.participant_count) + ' participants'}
          />
        )}
        <Metric label="Activités" value={fmt(data.activities)} />
        <Metric
          label="Jours actifs"
          value={fmt(data.active_days) + ' / ' + fmt(data.elapsed_days)}
        />
        <Metric label="Sports différents" value={fmt(data.sports_count)} />
        <Metric label="Succès différents obtenus" value={fmt(data.success_count)} />
        {final && (
          <Metric
            label="Meilleure semaine"
            value={data.best_week ? fmt(data.best_week.points) + ' pts' : '–'}
            detail={data.best_week ? 'Du ' + data.best_week.monday : undefined}
          />
        )}
        {final && (
          <Metric
            label="Classement équipe"
            value={rank(data.team_rank)}
            detail={
              data.team_name
                ? data.team_name +
                  ' · ' +
                  fmt(data.team_count) +
                  ' équipe' +
                  (data.team_count === 1 ? '' : 's')
                : 'Sans équipe'
            }
          />
        )}
      </div>
      {!final && data.week && (
        <div className="recap-week-days" aria-label="Jours actifs">
          {recapDays(data.week, data.from_day, data.to_day, data.active_dates).map((d, i) => (
            <div key={d.date}>
              <span
                className={
                  'recap-day' +
                  (d.active ? ' is-active' : '') +
                  (!d.available ? ' is-unavailable' : '')
                }
                role="img"
                aria-label={
                  d.date +
                  (d.active ? ' : actif' : d.available ? ' : aucune activité' : ' : hors période')
                }
                title={
                  d.date +
                  (d.active ? ' : actif' : d.available ? ' : aucune activité' : ' : hors période')
                }
              >
                <Glyph name={d.active ? 'check' : 'calendar'} size={16} />
              </span>
              <small>{weekDays[i]}</small>
            </div>
          ))}
        </div>
      )}
      <PointSplit data={data} />
      {final && data.sports.length > 0 && (
        <div className="recap-sports">
          <h4>Mes sports</h4>
          {data.sports.map((s) => (
            <div key={s.rule_id} className="profile-stat-sport">
              <div>
                <span className="sport-name">
                  <SportIcon label={s.label} />
                  {s.label}
                </span>
                <small>
                  {fmt(s.quantity)} {s.unit}
                </small>
                <strong>{fmt(s.points)} pts</strong>
              </div>
              <div className="profile-stat-track">
                <span style={{ width: (Math.max(0, Number(s.points)) / max) * 100 + '%' }} />
              </div>
            </div>
          ))}
        </div>
      )}
      <RecapMedals data={data} />
      {final && data.event_totals && (
        <div className="recap-collective">
          <h4>Bilan collectif de l’événement</h4>
          <div className="recap-metrics">
            <Metric label="Participants" value={fmt(data.participant_count)} />
            <Metric
              label="Participants actifs"
              value={fmt(data.event_totals.active_participants)}
            />
            <Metric label="Activités enregistrées" value={fmt(data.event_totals.activities)} />
            <Metric
              label="Points individuels cumulés"
              value={fmt(data.event_totals.individual_points) + ' pts'}
            />
          </div>
        </div>
      )}
      {final && <p className="recap-motto">Toutes les activités comptent.</p>}
    </div>
  )
}
export default function SportRecap({
  event,
  final = false,
  defaultOpen = true,
  revision,
  participantName
}: {
  event: EventInfo
  final?: boolean
  defaultOpen?: boolean
  revision: number
  participantName?: string
}) {
  const weeks = recapWeeks(event.starts_on, event.ends_on, today())
  const [open, setOpen] = useState(defaultOpen)
  const [selected, setSelected] = useState('')
  const [retry, setRetry] = useState(0)
  const week = weeks.some((w) => w.week === selected) ? selected : (weeks.at(-1)?.week ?? '')
  const [results, setResults] = useState<{ key: string; data: Recap | null; error: string }[]>([])
  const key = JSON.stringify([event.id, final ? null : week, revision, retry])
  const current = results.find((r) => r.key === key) ?? null
  const enabled = open && (final || !!week)
  useEffect(() => {
    if (!enabled || !db || current) return
    const c = new AbortController()
    async function load() {
      try {
        const { data, error } = await readWithTimeout(
          db!.rpc('my_sport_recap', { p_challenge: event.id, p_week: final ? null : week }),
          20000,
          c.signal
        )
        if (error) throw error
        if (!c.signal.aborted)
          setResults((old) =>
            [
              { key, data: data as Recap | null, error: '' },
              ...old.filter((r) => r.key !== key)
            ].slice(0, 6)
          )
      } catch (e) {
        if (!c.signal.aborted)
          setResults((old) =>
            [{ key, data: null, error: err(e) }, ...old.filter((r) => r.key !== key)].slice(0, 6)
          )
      }
    }
    void load()
    return () => c.abort()
  }, [enabled, key, event.id, final, week, current])
  return (
    <details
      className="profile-statistics sport-recap"
      open={open}
      onToggle={(e) => setOpen(e.currentTarget.open)}
    >
      <summary className="profile-statistics-title">
        <Glyph name={final ? 'trophy' : 'calendar'} size={21} />
        <strong>{final ? 'Mon bilan sportif' : 'Ma semaine'}</strong>
        <span aria-hidden="true">⌄</span>
      </summary>
      <div className="profile-statistics-body">
        {open && (
          <>
            {!final && !week ? (
              <p className="sub">Le challenge n’a pas encore commencé.</p>
            ) : (
              <>
                {!final && (
                  <label className="recap-week-picker">
                    Semaine
                    <select value={week} onChange={(e) => setSelected(e.target.value)}>
                      {weeks.map((w) => (
                        <option value={w.week} key={w.week}>
                          Semaine {w.number} · {w.week.slice(8, 10)}/{w.week.slice(5, 7)}
                        </option>
                      ))}
                    </select>
                  </label>
                )}
                {!current ? (
                  <p role="status">Chargement du bilan…</p>
                ) : current.error ? (
                  <p role="alert" className="admin-error">
                    Bilan momentanément indisponible.{' '}
                    <button type="button" className="link" onClick={() => setRetry((v) => v + 1)}>
                      Réessayer
                    </button>
                  </p>
                ) : current.data ? (
                  <>
                    <RecapBody data={current.data} final={final} />
                    {final && (
                      <ShareableRecap
                        event={event}
                        data={current.data}
                        participantName={participantName}
                      />
                    )}
                    <button type="button" className="link" onClick={() => setRetry((v) => v + 1)}>
                      Actualiser le bilan
                    </button>
                  </>
                ) : (
                  <p className="sub">Ce bilan n’est pas disponible.</p>
                )}
              </>
            )}
          </>
        )}
      </div>
    </details>
  )
}
