// Personal, cross-event view. It is intentionally loaded only when opened;
// there is no per-event fan-out, polling or download of activity histories.
import { useEffect, useMemo, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
import { err } from './admin-common'
import { fmt } from './app-model'
import { formatDateRange } from './portal-utils.mjs'
import { dateLabel } from './program-utils.mjs'
import { adherence, overviewPeriod, overviewYears } from './sport-overview.mjs'
import type { SportOverview, SportEvent, SportVolume } from './sport-overview.mjs'
import { Glyph, SportIcon, Status } from './ui'
import { Medal } from './SuccessMedal'

const percentage = (row: Parameters<typeof adherence>[0]) => {
  const value = adherence(row)
  return value == null ? '—' : fmt(value) + ' %'
}

function EventHistory({ events, open }: { events: SportEvent[]; open: (id: string) => void }) {
  const [limit, setLimit] = useState(8)
  const [kind, setKind] = useState('')
  const visible = events.filter((e) => !kind || e.event_type === kind)
  return (
    <section>
      <div className="sport-overview-heading">
        <h2>Mes événements</h2>
        <label>
          <span className="sr-only">Type d’événement</span>
          <select
            value={kind}
            onChange={(e) => {
              setKind(e.target.value)
              setLimit(8)
            }}
          >
            <option value="">Tous les événements</option>
            <option value="challenge">Challenges</option>
            <option value="program">Programmes</option>
          </select>
        </label>
      </div>
      {visible.length ? (
        <div className="sport-overview-events">
          {visible.slice(0, limit).map((e) => (
            <article key={e.id} className="sport-overview-event">
              <div className="sport-overview-event-info">
                <small className="sport-overview-kind">
                  <Glyph name={e.event_type === 'program' ? 'calendar' : 'trophy'} size={15} />
                  {e.event_type === 'program' ? 'Programme' : 'Challenge'}
                </small>
                <h3>{e.name}</h3>
                <small>{formatDateRange(e.starts_on, e.ends_on)}</small>
                <Status status={e.status} archived={e.archived} />
              </div>
              <div className="sport-overview-event-result">
                {e.event_type === 'challenge' ? (
                  <>
                    <strong>{fmt(Number(e.points ?? 0))} pts</strong>
                    <small>
                      {fmt(e.activities)} activités · {fmt(e.successes)} succès
                    </small>
                  </>
                ) : (
                  <>
                    <strong>{percentage(e)}</strong>
                    <small>
                      {fmt(e.completed)}/{fmt(e.planned)} séances terminées
                    </small>
                  </>
                )}
              </div>
              <button className="outline" type="button" onClick={() => open(e.id)}>
                Ouvrir
              </button>
            </article>
          ))}
        </div>
      ) : (
        <p className="sub">Tu n’as pas encore rejoint d’événement de ce type.</p>
      )}
      {visible.length > limit && (
        <button className="outline sport-overview-more" onClick={() => setLimit((n) => n + 8)}>
          Afficher plus d’événements
        </button>
      )}
    </section>
  )
}

function Volumes({
  rows,
  kind
}: {
  rows: SportVolume[]
  kind: 'challenge' | 'program' | 'shared'
}) {
  const [limit, setLimit] = useState(8)
  const volumes = rows.filter((s) => s.kind === kind)
  return (
    <div className="sport-overview-volume">
      <h3>
        <Glyph
          name={kind === 'challenge' ? 'trophy' : kind === 'program' ? 'calendar' : 'activity'}
          size={18}
        />
        {kind === 'challenge'
          ? 'Challenges'
          : kind === 'program'
            ? 'Programmes'
            : 'Activités partagées'}
      </h3>
      {volumes.length ? (
        <ul className="sport-overview-list">
          {volumes.slice(0, limit).map((s) => (
            <li key={JSON.stringify([s.sport, s.unit])}>
              <SportIcon label={s.sport} />
              <div>
                <strong>{s.sport}</strong>
                <small>
                  {fmt(s.declarations)} déclaration{s.declarations !== 1 ? 's' : ''}
                </small>
              </div>
              <strong className="sport-overview-quantity">
                {fmt(s.quantity)} <small>{s.unit}</small>
              </strong>
            </li>
          ))}
        </ul>
      ) : (
        <p className="sub">Pas encore d’activité sur cette période.</p>
      )}
      {volumes.length > limit && (
        <button className="link" onClick={() => setLimit((n) => n + 8)}>
          Afficher plus de sports
        </button>
      )}
    </div>
  )
}

function OverviewContent({ data, onOpen }: { data: SportOverview; onOpen: (id: string) => void }) {
  const [year, setYear] = useState('')
  const { totals, volumes, months } = useMemo(() => overviewPeriod(data, year), [data, year])
  const max = Math.max(1, ...months.map((m) => m.activities + m.declarations + (m.shared ?? 0)))
  const years = overviewYears(data)
  return (
    <>
      <div className="sport-overview-heading sport-overview-period">
        <h2>Mes statistiques</h2>
        <label>
          <span className="sr-only">Période</span>
          <select value={year} onChange={(e) => setYear(e.target.value)}>
            <option value="">Depuis le début</option>
            {years.map((y) => (
              <option key={y} value={y}>
                {y}
              </option>
            ))}
          </select>
        </label>
      </div>
      <div className="sport-overview-metrics">
        {[
          {
            label: 'Activités',
            value: fmt(totals.activities + totals.declarations + totals.shared),
            icon: 'activity'
          },
          {
            label: 'Séances déclarées',
            value: fmt(totals.completed + totals.partial),
            icon: 'calendar'
          },
          { label: 'Jours actifs', value: fmt(totals.active_days), icon: 'check' },
          { label: 'Succès en challenge', value: fmt(totals.successes), icon: 'trophy' }
        ].map((m) => (
          <section className="sport-overview-metric" key={m.label}>
            <small>{m.label}</small>
            <strong>{m.value}</strong>
            <Glyph name={m.icon as 'activity' | 'calendar' | 'check' | 'trophy'} size={20} />
          </section>
        ))}
      </div>
      <div className="sport-overview-grid">
        <section>
          <div className="sport-overview-heading">
            <h2>Activité mensuelle</h2>
            <small className="sub">{year || '12 derniers mois'}</small>
          </div>
          <div className="sport-overview-chart-scroll">
            <div className="sport-overview-chart" role="list" aria-label="Déclarations par mois">
              {months.map((m) => {
                const title =
                  dateLabel(m.month, { month: 'long', year: 'numeric' }) +
                  (m.future
                    ? ' : à venir'
                    : ': ' + (m.activities + m.declarations + (m.shared ?? 0)) + ' activités')
                return (
                  <div
                    className={'sport-overview-bar-item' + (m.future ? ' future' : '')}
                    key={m.month}
                    role="listitem"
                    aria-label={title}
                    title={title}
                  >
                    <div className="sport-overview-bar-space">
                      {!m.future && (
                        <small>{m.activities + m.declarations + (m.shared ?? 0) || '–'}</small>
                      )}
                      <div
                        className="sport-overview-bar"
                        style={{
                          height:
                            ((m.activities + m.declarations + (m.shared ?? 0)) / max) * 100 + '%'
                        }}
                      >
                        <div style={{ flex: m.shared ?? 0 }} className="shared-bar" />
                        <div style={{ flex: m.declarations }} className="program-bar" />
                        <div style={{ flex: m.activities }} className="challenge-bar" />
                      </div>
                    </div>
                    <small>{dateLabel(m.month, { month: 'short' }).replace('.', '')}</small>
                  </div>
                )
              })}
            </div>
          </div>
          <div className="sport-overview-legend">
            <span>
              <i className="challenge-bar" />
              Challenges
            </span>
            <span>
              <i className="program-bar" />
              Programmes
            </span>
            {months.some((m) => m.shared > 0) && (
              <span>
                <i className="shared-bar" />
                Partagées
              </span>
            )}
          </div>
          <p className="sub">
            Une activité ajoutée à plusieurs événements compte une seule fois ici.
          </p>
        </section>
        <section className="sport-overview-adherence">
          <h2>Assiduité aux programmes</h2>
          <strong className="sport-overview-adherence-value">{percentage(totals)}</strong>
          {totals.planned ? (
            <>
              <div
                className="sport-overview-progress"
                aria-label={
                  fmt(totals.completed) +
                  ' séances terminées, ' +
                  fmt(totals.partial) +
                  ' partielles, ' +
                  fmt(totals.planned - totals.completed - totals.partial) +
                  ' non réalisées'
                }
              >
                <div className="challenge-bar" style={{ flex: totals.completed }} />
                <div className="program-bar" style={{ flex: totals.partial }} />
                <div style={{ flex: totals.planned - totals.completed - totals.partial }} />
              </div>
              <dl className="sport-overview-session-counts">
                <div>
                  <dt>Terminées</dt>
                  <dd>{fmt(totals.completed)}</dd>
                </div>
                <div>
                  <dt>Partielles</dt>
                  <dd>{fmt(totals.partial)}</dd>
                </div>
                <div>
                  <dt>Non réalisées</dt>
                  <dd>{fmt(totals.planned - totals.completed - totals.partial)}</dd>
                </div>
              </dl>
              <p className="sub">
                Tes objectifs réalisés jusqu’à aujourd’hui, sans compter les jours de repos ni les
                séances annulées.
              </p>
            </>
          ) : (
            <p className="sub">Pas de séance prévue sur cette période.</p>
          )}
        </section>
      </div>
      <section>
        <h2>Mes sports</h2>
        <div className="sport-overview-volume-grid">
          <Volumes rows={volumes} kind="challenge" key={'challenge' + year} />
          <Volumes rows={volumes} kind="program" key={'program' + year} />
          {volumes.some((v) => v.kind === 'shared') && (
            <Volumes rows={volumes} kind="shared" key={'shared' + year} />
          )}
        </div>
      </section>
      {data.recent_successes.length > 0 && (
        <section>
          <h2>Mes derniers succès</h2>
          <div className="sport-overview-honors">
            {data.recent_successes.map((h) => (
              <article key={h.challenge_id + '|' + h.id}>
                <Medal icon={h.icon} size={42} />
                <div>
                  <strong>{h.label}</strong>
                  <small>
                    {h.event_name} ·{' '}
                    {dateLabel(h.activity_date, {
                      day: 'numeric',
                      month: 'short',
                      year: 'numeric'
                    })}
                  </small>
                </div>
              </article>
            ))}
          </div>
        </section>
      )}
      <EventHistory events={data.events} open={onOpen} />
    </>
  )
}

export default function PersonalSportOverview({
  onOpen,
  onBack
}: {
  onOpen: (id: string) => void
  onBack: () => void
}) {
  const [data, setData] = useState<SportOverview | null>(null)
  const [error, setError] = useState('')
  const [revision, setRevision] = useState(0)
  const [loading, setLoading] = useState(true)
  useEffect(() => {
    const controller = new AbortController()
    setLoading(true)
    setError('')
    if (!db) {
      setError('Supabase non configuré')
      setLoading(false)
      return
    }
    void readWithTimeout(db.rpc('my_sport_overview'), 20000, controller.signal)
      .then(({ data, error }) => {
        if (error) throw error
        if (!data) throw Error('Bilan indisponible')
        if (!controller.signal.aborted) setData(data as SportOverview)
      })
      .catch((e) => {
        if (!controller.signal.aborted) {
          setData(null)
          setError(err(e))
        }
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false)
      })
    return () => controller.abort()
  }, [revision])
  return (
    <div className="sport-overview">
      <div className="sport-overview-heading">
        <div>
          <button type="button" className="link" onClick={onBack}>
            ← Accueil du site
          </button>
          <h1>Mon bilan sportif</h1>
          <p className="sub">Tes challenges et tes entraînements, au fil des mois.</p>
        </div>
        <button
          type="button"
          className="outline"
          disabled={loading}
          onClick={() => setRevision((n) => n + 1)}
        >
          <Glyph name="refresh" size={17} /> {loading ? 'Chargement…' : 'Actualiser'}
        </button>
      </div>
      {error ? (
        <section role="alert">
          <p>{error}</p>
          <button className="outline" onClick={() => setRevision((n) => n + 1)}>
            Réessayer
          </button>
        </section>
      ) : data ? (
        <OverviewContent data={data} onOpen={onOpen} />
      ) : (
        <section role="status">On prépare ton bilan…</section>
      )}
    </div>
  )
}
