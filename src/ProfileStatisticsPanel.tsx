import { useMemo, useState } from 'react'
import { Glyph, SportIcon, Progress } from './ui'
import {
  addDays,
  monthCells,
  progression,
  shiftMonth,
  summarizeStats,
  editionWeeks,
  streakBonusProgress
} from './profile-statistics.mjs'
import type { ProfileStatistics } from './profile-statistics.mjs'

const numberFormat = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 })
const fmt = (n: number) => numberFormat.format(n)
const localDate = () =>
  new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Toronto',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  })
    .formatToParts(new Date())
    .filter((p) => p.type === 'year' || p.type === 'month' || p.type === 'day')
    .reduce((a, p) => ({ ...a, [p.type]: p.value }), {} as Record<string, string>)
const short = (d: string) => d.slice(8, 10) + '/' + d.slice(5, 7)
const monthLabel = (m: string) =>
  new Intl.DateTimeFormat('fr-CA', { month: 'long', year: 'numeric', timeZone: 'UTC' }).format(
    new Date(m + '-01T00:00:00Z')
  )

function Progression({ stats }: { stats: ProfileStatistics }) {
  const rows = useMemo(() => progression(stats), [stats])
  const [index, setIndex] = useState(-1)
  if (!rows.length) return null
  const active = index < 0 ? rows.length - 1 : Math.min(index, rows.length - 1)
  const upper = Math.ceil(Math.max(1, ...rows.map((r) => r.points)) / 4) * 4
  const x = (i: number) => 48 + (rows.length === 1 ? 0 : i / (rows.length - 1)) * 680
  const y = (n: number) => 192 - (n / upper) * 164
  const line = rows.map((r, i) => x(i) + ',' + y(r.points)).join(' ')
  const ticks = [
    ...new Set([
      0,
      Math.floor((rows.length - 1) / 3),
      Math.floor(((rows.length - 1) * 2) / 3),
      rows.length - 1
    ])
  ]
  return (
    <div className="profile-stat-chart">
      <h4>Progression des points</h4>
      <svg
        className="profile-progress-svg"
        viewBox="0 0 750 224"
        role="img"
        aria-label="Évolution des points cumulés, bonus compris"
        onPointerMove={(e) => {
          if (e.pointerType === 'mouse' || e.buttons) {
            const b = e.currentTarget.getBoundingClientRect()
            setIndex(
              Math.max(
                0,
                Math.min(
                  rows.length - 1,
                  Math.round(
                    ((((e.clientX - b.left) / b.width) * 750 - 48) / 680) * (rows.length - 1)
                  )
                )
              )
            )
          }
        }}
        onPointerDown={(e) => {
          const b = e.currentTarget.getBoundingClientRect()
          setIndex(
            Math.max(
              0,
              Math.min(
                rows.length - 1,
                Math.round(
                  ((((e.clientX - b.left) / b.width) * 750 - 48) / 680) * (rows.length - 1)
                )
              )
            )
          )
        }}
      >
        <title>Points cumulés, bonus compris</title>
        {[0, 1, 2, 3, 4].map((i) => (
          <g key={i}>
            <line
              x1="48"
              x2="728"
              y1={y((i * upper) / 4)}
              y2={y((i * upper) / 4)}
              stroke="currentColor"
              opacity=".15"
            />
            <text x="40" y={y((i * upper) / 4) + 4} textAnchor="end">
              {fmt((i * upper) / 4)}
            </text>
          </g>
        ))}
        <polygon
          points={x(0) + ',192 ' + line + ' ' + x(rows.length - 1) + ',192'}
          fill="var(--brand-soft)"
        />
        <polyline
          points={line}
          stroke="var(--brand)"
          strokeWidth="3"
          fill="none"
          strokeLinejoin="round"
          strokeLinecap="round"
        />
        {ticks.map((i) => (
          <text
            key={i}
            x={x(i)}
            y="215"
            textAnchor={i === 0 ? 'start' : i === rows.length - 1 ? 'end' : 'middle'}
          >
            {short(rows[i].date)}
          </text>
        ))}
        <line
          x1={x(active)}
          x2={x(active)}
          y1="28"
          y2="192"
          stroke="var(--brand)"
          strokeDasharray="4 4"
          opacity=".6"
        />
        <circle cx={x(active)} cy={y(rows[active].points)} r="5" fill="var(--brand)" />
      </svg>
      <div className="profile-stat-value">
        <span>{rows[active].date}</span>
        <strong>{fmt(rows[active].points)} pts cumulés</strong>
      </div>
      <label className="profile-stat-range">
        Jour affiché
        <input
          type="range"
          aria-label="Jour affiché dans la progression"
          min={0}
          max={rows.length - 1}
          value={active}
          disabled={rows.length <= 1}
          onChange={(e) => setIndex(Number(e.target.value))}
        />
      </label>
    </div>
  )
}
function Weeks({ stats, plannedEnd }: { stats: ProfileStatistics; plannedEnd?: string }) {
  const rows = useMemo(() => editionWeeks(stats, plannedEnd), [stats, plannedEnd])
  const max = rows.reduce((highest, row) => Math.max(highest, row.points), 1)
  if (!rows.length) return null
  return (
    <div className="profile-stat-chart">
      <h4>Points par semaine</h4>
      <div
        className="profile-week-scroll"
        tabIndex={0}
        role="region"
        aria-label="Toutes les semaines du challenge, défilement horizontal si nécessaire"
      >
        <div
          className="profile-week-bars"
          style={{ gridTemplateColumns: 'repeat(' + rows.length + ', minmax(54px,1fr))' }}
        >
          {rows.map((r, i) => (
            <div
              className={
                'profile-week-bar' + (r.future ? ' future' : '') + (r.current ? ' current' : '')
              }
              key={r.date}
              title={
                'Semaine ' +
                (i + 1) +
                ' · ' +
                r.date +
                ' au ' +
                addDays(r.date, 6) +
                ' · ' +
                (r.future
                  ? 'À venir'
                  : fmt(r.points) +
                    ' pts · Activités : ' +
                    fmt(r.sportPoints) +
                    ' · Bonus : ' +
                    fmt(r.bonusPoints))
              }
              aria-label={
                'Semaine ' +
                (i + 1) +
                ', du ' +
                r.date +
                ' au ' +
                addDays(r.date, 6) +
                ' : ' +
                (r.future
                  ? 'à venir'
                  : fmt(r.points) +
                    ' points, activités : ' +
                    fmt(r.sportPoints) +
                    ', bonus : ' +
                    fmt(r.bonusPoints))
              }
            >
              {r.future ? <strong>-</strong> : <strong>{fmt(r.points)}</strong>}
              <div className="profile-week-track">
                <span
                  className="week-sport"
                  style={{ height: Math.max(0, (r.sportPoints / max) * 100) + '%' }}
                />
                <span
                  className="week-bonus"
                  style={{ height: Math.max(0, (r.bonusPoints / max) * 100) + '%' }}
                />
              </div>
              <small>Sem. {i + 1}</small>
              <small>{short(r.date)}</small>
            </div>
          ))}
        </div>
      </div>
      <div className="profile-week-legend">
        <span>
          <i className="week-sport" />
          Activités
        </span>
        <span>
          <i className="week-bonus" />
          Bonus
        </span>
      </div>
      <small>Semaines du lundi au dimanche</small>
    </div>
  )
}
function Calendar({ stats }: { stats: ProfileStatistics }) {
  const first = stats.starts_on.slice(0, 7),
    last = stats.ends_on.slice(0, 7)
  const [month, setMonth] = useState(last >= first ? last : first)
  const [picked, setPicked] = useState('')
  const days = useMemo(() => new Map(stats.days.map((d) => [d.activity_date, d])), [stats])
  const max = useMemo(
    () => stats.days.reduce((largest, d) => Math.max(largest, d.activities), 1),
    [stats]
  )
  const selected = days.get(picked)
  const move = (delta: number) => {
    setMonth(shiftMonth(month, delta))
    setPicked('')
  }
  return (
    <div className="profile-stat-chart">
      <div className="profile-stat-heading">
        <h4>Calendrier d’activité</h4>
        <div className="stat-navigation">
          <button
            type="button"
            className="outline"
            aria-label="Mois précédent"
            disabled={month <= first}
            onClick={() => move(-1)}
          >
            ‹
          </button>
          <button
            type="button"
            className="outline"
            aria-label="Mois suivant"
            disabled={month >= last}
            onClick={() => move(1)}
          >
            ›
          </button>
        </div>
      </div>
      <p className="profile-calendar-month">{monthLabel(month)}</p>
      <div className="profile-calendar">
        {['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'].map((d) => (
          <small key={d}>{d}</small>
        ))}
        {monthCells(month).map((d, i) => {
          if (!d) return <span key={'empty-' + i} />
          const available = d >= stats.starts_on && d <= stats.ends_on,
            row = days.get(d),
            n = row?.activities ?? 0,
            level = n === 0 ? 0 : n / max <= 0.33 ? 1 : n / max <= 0.66 ? 2 : 3
          return (
            <button
              type="button"
              key={d}
              className={
                'profile-calendar-day level-' +
                level +
                (picked === d ? ' picked' : '') +
                (!available ? ' unavailable' : '')
              }
              disabled={!available}
              aria-pressed={picked === d}
              aria-label={
                d +
                ' : ' +
                n +
                ' activité(s), ' +
                fmt(Number(row?.sport_points ?? 0) + Number(row?.bonus_points ?? 0)) +
                ' pts'
              }
              onClick={() => setPicked(d)}
            >
              {Number(d.slice(8, 10))}
              {available && Number(row?.bonus_points ?? 0) > 0 && (
                <span className="calendar-bonus-dot" />
              )}
            </button>
          )
        })}
      </div>
      <div className="calendar-legend">
        <small>Moins actif</small>
        {[0, 1, 2, 3].map((i) => (
          <span className={'profile-calendar-day level-' + i} key={i} />
        ))}
        <small>Plus actif</small>
        <span className="calendar-bonus-dot" />
        <small>Bonus</small>
      </div>
      {picked && (
        <div className="profile-stat-value">
          <span>
            {picked} · {selected?.activities ?? 0} activité(s)
          </span>
          <strong>
            {fmt(Number(selected?.sport_points ?? 0) + Number(selected?.bonus_points ?? 0))} pts
          </strong>
        </div>
      )}
    </div>
  )
}
function StreakBonusPanel({ stats }: { stats: ProfileStatistics }) {
  const bonuses = stats.streak_bonuses ?? []
  const date = localDate(),
    asOf = [date.year, date.month, date.day].join('-')
  if (!bonuses.length) return null
  return (
    <div className="profile-stat-chart profile-streak-bonuses">
      <h4>Objectifs bonus de régularité</h4>
      {bonuses.map((b) => {
        const { progress, earned, complete, upcoming, ended } = streakBonusProgress(stats, b, asOf)
        const goal = Number(b.threshold)
        return (
          <article className="team-bonus-progress-card" key={b.id}>
            <div className="section-heading">
              <strong>{b.title}</strong>
              <strong className="member-bonus-points">+{fmt(Number(b.points))} pts</strong>
            </div>
            <p className="sub">
              {goal} jours actifs consécutifs · {short(b.starts_on)} - {short(b.ends_on)}
            </p>
            <div className="section-heading">
              <strong>
                {progress} / {goal} jours
              </strong>
              {complete || (progress === goal && earned > 0) ? (
                <span className="team-bonus-complete">
                  <Glyph name="check" size={16} /> Bonus obtenu
                </span>
              ) : upcoming ? (
                <small>À venir</small>
              ) : ended ? (
                <small>Période terminée</small>
              ) : null}
            </div>
            <Progress
              value={progress}
              limit={goal}
              label={b.title + ' : jours actifs consécutifs'}
            />
            {b.frequency === 'daily' && earned > 0 && (
              <small>
                {earned} bonus obtenu{earned > 1 ? 's' : ''} · +{fmt(earned * Number(b.points))} pts
                cumulés
              </small>
            )}
          </article>
        )
      })}
    </div>
  )
}
export default function ProfileStatisticsPanel({
  stats,
  plannedEnd,
  total,
  bonusTotal,
  bonusCount
}: {
  stats: ProfileStatistics
  plannedEnd?: string
  total: number
  bonusTotal: number
  bonusCount: number
}) {
  const summary = useMemo(() => summarizeStats(stats), [stats])
  const max = Math.max(1, ...stats.sports.map((s) => Number(s.points)))
  const bonusMax =
    stats.bonus_max == null ? null : Math.max(Number(bonusTotal), Number(stats.bonus_max))
  return (
    <details className="profile-statistics" open>
      <summary className="profile-statistics-title">
        <Glyph name="activity" size={21} /> <strong>Statistiques personnelles</strong>
        <span>⌄</span>
      </summary>
      <div className="profile-statistics-body">
        <div className="profile-stat-metrics">
          <div>
            <small>Activités réalisées</small>
            <strong>{fmt(total)}</strong>
          </div>
          <div>
            <small>Jours actifs</small>
            <strong>
              {summary.activeDays} / {summary.elapsed}
            </strong>
          </div>
          <div>
            <small>Série actuelle</small>
            <strong>{summary.current} j</strong>
          </div>
          <div>
            <small>Meilleure série</small>
            <strong>{summary.best} j</strong>
          </div>
          <div>
            <small>Meilleure semaine</small>
            <strong>{fmt(summary.bestWeek?.[1] ?? 0)} pts</strong>
            {summary.bestWeek && (
              <small>
                Du {short(summary.bestWeek[0])} au {short(addDays(summary.bestWeek[0], 6))}
              </small>
            )}
          </div>
        </div>
        <StreakBonusPanel stats={stats} />
        {summary.elapsed > 0 && <Progression stats={stats} />}
        <Weeks stats={stats} plannedEnd={plannedEnd} />
        {summary.elapsed === 0 ? (
          <p className="sub">L’édition n’a pas encore commencé.</p>
        ) : (
          <>
            <div className="profile-stat-chart">
              <h4>Répartition par activité</h4>
              {!stats.sports.length && !bonusCount && !bonusMax && (
                <p className="sub">Aucune activité ou bonus pour le moment.</p>
              )}
              {stats.sports.map((s) => (
                <div className="profile-stat-sport" key={s.rule_id}>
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
                    <span style={{ width: (Number(s.points) / max) * 100 + '%' }} />
                  </div>
                </div>
              ))}
              {(bonusCount > 0 || Number(bonusMax) > 0) && (
                <div className="profile-stat-sport stat-bonus">
                  <div>
                    <span className="sport-name">
                      <Glyph name="bolt" size={18} />
                      Bonus
                    </span>
                    <small>{bonusCount} bonus</small>
                    <strong>
                      {fmt(bonusTotal)}
                      {bonusMax !== null ? ' / ' + fmt(bonusMax) : ''} pts
                    </strong>
                  </div>
                  {bonusMax !== null && bonusMax > 0 && (
                    <div
                      className="profile-stat-track"
                      role="progressbar"
                      aria-label="Points bonus sur le maximum de l’édition"
                      aria-valuemin={0}
                      aria-valuemax={bonusMax}
                      aria-valuenow={Number(bonusTotal)}
                    >
                      <span
                        style={{
                          width:
                            Math.min(100, Math.max(0, (Number(bonusTotal) / bonusMax) * 100)) + '%'
                        }}
                      />
                    </div>
                  )}
                </div>
              )}
            </div>
            <Calendar stats={stats} />
          </>
        )}
      </div>
    </details>
  )
}
