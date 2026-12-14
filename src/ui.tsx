// Composants de présentation partagés : navigation, marque, pictogrammes et classements.
import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useMemo, useState } from 'react'
import type { ReactNode } from 'react'
import { orderSports, sportKey } from './sports-order.mjs'
import { Medal } from './SuccessMedal'
import { sortRankRows, rankMovement, rankingWindow, rankingGaps } from './ranking-utils.mjs'
type IconName =
  | 'home'
  | 'activity'
  | 'trophy'
  | 'team'
  | 'rules'
  | 'settings'
  | 'sun'
  | 'moon'
  | 'plus'
  | 'refresh'
  | 'copy'
  | 'bolt'
  | 'calendar'
  | 'logout'
  | 'check'
  | 'star'
const paths: Record<IconName, ReactNode> = {
  home: (
    <>
      <path d="m3 10 9-7 9 7v10a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z" />
    </>
  ),
  activity: <path d="M2 12h5l3-8 4 16 3-8h5" />,
  trophy: (
    <>
      <path d="M8 3h8v5a4 4 0 0 1-8 0zM8 5H4v2a4 4 0 0 0 4 4m8-6h4v2a4 4 0 0 1-4 4M12 12v5m-5 4h10m-8-4h6l2 4H7z" />
    </>
  ),
  team: (
    <>
      <circle cx="9" cy="8" r="3" />
      <path d="M3 20v-3a6 6 0 0 1 12 0v3M16 5a3 3 0 0 1 0 6m2 3a5 5 0 0 1 3 5" />
    </>
  ),
  rules: (
    <>
      <rect x="5" y="3" width="14" height="18" rx="2" />
      <path d="M9 8h6M9 12h6m-6 4h4" />
    </>
  ),
  settings: (
    <>
      <circle cx="12" cy="12" r="3" />
      <path d="m10 3-.7 2.7-2.5 1.5-2.7-.7L2 10l2 2-2 2 2.1 3.5 2.7-.7 2.5 1.5L10 21h4l.7-2.7 2.5-1.5 2.7.7L22 14l-2-2 2-2-2.1-3.5-2.7.7-2.5-1.5L14 3z" />
    </>
  ),
  sun: (
    <>
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5" />
    </>
  ),
  moon: <path d="M20.9 13.4A9 9 0 0 1 10.6 3.1 9 9 0 1 0 20.9 13.4Z" />,
  plus: <path d="M12 5v14M5 12h14" />,
  refresh: (
    <>
      <path d="M20 7v5h-5M4 17v-5h5M5 9a8 8 0 0 1 13-4l2 3M19 15a8 8 0 0 1-13 4l-2-3" />
    </>
  ),
  copy: (
    <>
      <rect x="8" y="8" width="12" height="12" rx="2" />
      <path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" />
    </>
  ),
  bolt: <path d="m13 2-9 12h7l-1 8 10-12h-7z" />,
  calendar: (
    <>
      <rect x="3" y="5" width="18" height="16" rx="2" />
      <path d="M7 3v4m10-4v4M3 10h18" />
    </>
  ),
  logout: (
    <>
      <path d="M10 17l5-5-5-5m5 5H3m10-8h6a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-6" />
    </>
  ),
  check: <path d="m5 12 4 4L19 6" />,
  star: (
    <path d="m12 3 2.8 5.7 6.3.9-4.55 4.45 1.08 6.28L12 17.35l-5.63 2.98 1.08-6.28L2.9 9.6l6.3-.9z" />
  )
}
export function Glyph({ name, size = 20 }: { name: IconName; size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      {paths[name]}
    </svg>
  )
}
// The continuous Ze monogram is exclusive to the brand, not the points/bonus glyph.
export function BrandBolt({ size = 32 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="4 4 32 32"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      <path d="M19.4 18.7 25.9 9.6 8.3 16.8 17.2 20.4 9.8 29.1 27.1 23.3 C30.9 22.1 32.3 19.8 30.1 18.7 C26.7 16.9 22.5 21.3 23.2 24.7 C24 29.2 29.6 27.8 32.5 24.2" />
    </svg>
  )
}
export function Brand() {
  return (
    <div className="brand">
      <span className="brand-mark">
        <BrandBolt />
      </span>
      <span className="brand-text">
        ZeChallenge<span> sportif</span>
        <small>CHAQUE EFFORT COMPTE</small>
        <span className="brand-sports" aria-hidden="true">
          {['Course', 'Vélo', 'Aviron', 'Natation'].map((label) => (
            <SportIcon key={label} label={label} />
          ))}
        </span>
      </span>
    </div>
  )
}
type Theme = 'light' | 'dark'
function initialTheme(): Theme {
  try {
    const saved = localStorage.getItem('challenge-theme')
    if (saved === 'light' || saved === 'dark') return saved
  } catch {}
  return typeof window !== 'undefined' && window.matchMedia('(prefers-color-scheme: dark)').matches
    ? 'dark'
    : 'light'
}
export function useTheme() {
  const [theme, setTheme] = useState<Theme>(initialTheme)
  useEffect(() => {
    document.documentElement.dataset.theme = theme
    try {
      localStorage.setItem('challenge-theme', theme)
    } catch {}
    document
      .querySelector('meta[name="theme-color"]')
      ?.setAttribute('content', theme === 'dark' ? '#101d29' : '#f5f3ee')
  }, [theme])
  return { theme, toggle: () => setTheme((t) => (t === 'dark' ? 'light' : 'dark')) }
}
export function MainNav({
  tab,
  isAdmin,
  onChange,
  restricted = false
}: {
  tab: string
  isAdmin: boolean
  onChange: (name: string) => void
  restricted?: boolean
}) {
  const tabs: { name: string; icon: IconName }[] = [
    { name: 'Accueil', icon: 'home' },
    { name: 'Activités', icon: 'activity' },
    { name: 'Classements', icon: 'trophy' },
    { name: 'Équipe', icon: 'team' },
    { name: 'Barèmes', icon: 'rules' }
  ]
  if (isAdmin) tabs.push({ name: 'Administration', icon: 'settings' })
  return (
    <nav className="main-nav" aria-label="Navigation principale">
      {tabs
        .filter((t) => !restricted || t.name === 'Administration')
        .map((t) => (
          <button
            key={t.name}
            type="button"
            className={'nav-' + t.icon + (tab === t.name ? ' selected' : '')}
            aria-current={tab === t.name ? 'page' : undefined}
            onClick={() => onChange(t.name)}
          >
            <Glyph name={t.icon} />
            <span>{t.name}</span>
          </button>
        ))}
    </nav>
  )
}
export function Status({ status, archived }: { status: string; archived?: boolean }) {
  const label = archived
    ? 'Archivé'
    : status === 'draft'
      ? 'Brouillon'
      : status === 'closed'
        ? 'Clôturé'
        : status === 'published'
          ? 'Publié'
          : status
  return (
    <span
      className={
        'status-chip ' +
        (archived || status === 'closed'
          ? 'inactive'
          : status === 'published'
            ? 'published'
            : 'draft')
      }
    >
      <span className="status-dot" />
      {label}
    </span>
  )
}
export function Empty({ title, description }: { title: string; description?: string }) {
  return (
    <div className="empty-state">
      <span className="empty-icon">
        <Glyph name="activity" size={24} />
      </span>
      <strong>{title}</strong>
      {description && <p>{description}</p>}
    </div>
  )
}
export function Progress({ value, limit, label }: { value: number; limit: number; label: string }) {
  const percent = limit > 0 ? Math.min(100, Math.max(0, (value / limit) * 100)) : 100
  return (
    <div
      className="progress-track"
      role="progressbar"
      aria-label={label}
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={Math.round(percent)}
    >
      <div
        className={percent >= 100 ? 'progress-fill complete' : 'progress-fill'}
        style={{ width: percent + '%' }}
      />
    </div>
  )
}
export type Rank = {
  id: string
  name: string
  points: number
  weekly_points: number
  activity_count: number
  weekly_activity_count: number
  quota_count: number
  emblem?: string | null
  total_rank?: number
  weekly_rank?: number
  quota_rank?: number
  rank_change?: number | null
  weekly_rank_change?: number | null
}
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
export function Ranking({
  rows,
  mode,
  onProfile,
  teamRanking = false,
  display = 'all',
  ownId,
  onShowOwn,
  competition = false
}: {
  rows: Rank[]
  mode: string
  onProfile?: (id: string) => void
  teamRanking?: boolean
  display?: 'top' | 'near' | 'all'
  ownId?: string
  onShowOwn?: () => void
  competition?: boolean
}) {
  const byQuota = mode === 'quotas'
  const score = (r: Rank) =>
    Number(byQuota ? r.quota_count : mode === 'week' ? r.weekly_points : r.points)
  const sorted = useMemo(() => sortRankRows(rows, mode), [rows, mode])
  const { entries, ownRank, fallback } = useMemo(
    () => rankingWindow(sorted, display, ownId),
    [sorted, display, ownId]
  )
  if (!sorted.length)
    return (
      <Empty
        title="Aucun résultat pour le moment"
        description={
          teamRanking
            ? 'Les équipes apparaîtront ici après leur création.'
            : 'Les participants apparaîtront ici après leur inscription.'
        }
      />
    )
  const top = sorted.slice(0, 3)
  const ownLabel = teamRanking ? 'Ton équipe' : 'Toi'
  const own = ownRank == null ? null : sorted[ownRank - 1]
  const ownVisible = entries.some((e) => e.row.id === ownId)
  const gaps = competition ? rankingGaps(sorted, ownId, mode) : null
  const count = (r: Rank) => Number(mode === 'week' ? r.weekly_activity_count : r.activity_count)
  const name = (r: Rank) =>
    onProfile ? (
      <button
        type="button"
        className="link profile-link ranking-name"
        onClick={() => onProfile(r.id)}
      >
        {r.name}
      </button>
    ) : (
      r.name
    )
  const movement = (r: Rank) => {
    const m = rankMovement(r, mode)
    return m ? (
      <span className={'rank-movement ' + m.kind} aria-label={m.label} title={m.label}>
        {m.text}
      </span>
    ) : null
  }
  const showMovement = !byQuota && sorted.some((r) => rankMovement(r, mode) !== null)
  return (
    <>
      <div className="podium" aria-label="Les trois premiers du classement">
        {top.map((r, i) => (
          <div
            key={r.id}
            className={'podium-card podium-' + (i + 1) + (r.id === ownId ? ' podium-own' : '')}
          >
            <span className="podium-position">{i + 1}</span>
            <span className={'podium-name' + (teamRanking ? ' podium-team-name' : '')}>
              {teamRanking && (
                <Medal icon={r.emblem ?? 'team:neutral'} size={32} showTitle={false} />
              )}
              <span>
                {name(r)}
                {r.id === ownId && <small className="ranking-own-label">{ownLabel}</small>}
              </span>
            </span>
            <strong>{fmt(score(r))}</strong>
            <small>
              {byQuota ? 'quotas atteints' : 'pts'} ·{' '}
              {byQuota ? fmt(Number(r.points)) + ' pts' : fmt(Number(r.quota_count)) + ' quota(s)'}
            </small>
            {movement(r)}
          </div>
        ))}
      </div>
      {own && (
        <div className="ranking-own-summary">
          <div>
            <small>{teamRanking ? 'Position de ton équipe' : 'Ta position'}</small>
            <strong>
              {ownRank} / {sorted.length}
            </strong>
          </div>
          <div className="ranking-own-score">
            <strong>
              {fmt(score(own))} {byQuota ? 'quotas' : 'pts'}
            </strong>
            {movement(own)}
          </div>
          {!ownVisible && onShowOwn && (
            <button type="button" className="link" onClick={onShowOwn}>
              {teamRanking ? 'Voir la position de mon équipe' : 'Voir ma position'}
            </button>
          )}
        </div>
      )}
      {gaps && (
        <div className="chrono-gap-board" aria-label="Écarts au classement">
          <div>
            <small>{gaps.position === 1 ? 'En tête' : 'Écart devant'}</small>
            <strong>
              {gaps.position === 1 ? '01' : gaps.ahead === null ? '–' : fmt(gaps.ahead) + ' pts'}
            </strong>
            <span>
              {gaps.position === 1
                ? 'Première position'
                : gaps.ahead === 0
                  ? 'À égalité de points'
                  : 'À rattraper'}
            </span>
          </div>
          <div>
            <small>Écart derrière</small>
            <strong>{gaps.behind === null ? '–' : fmt(gaps.behind) + ' pts'}</strong>
            <span>
              {gaps.behind === null
                ? 'Aucun concurrent derrière'
                : gaps.behind === 0
                  ? 'À égalité de points'
                  : 'Avance en points'}
            </span>
          </div>
          <div>
            <small>Écart à la tête</small>
            <strong>{gaps.leader === null ? '–' : fmt(gaps.leader) + ' pts'}</strong>
            <span>{gaps.position === 1 ? 'Première position' : 'Sur la première position'}</span>
          </div>
        </div>
      )}
      {fallback && (
        <p className="sub">
          {teamRanking
            ? 'Tu n’as pas d’équipe classée.'
            : 'Tu n’as pas de position dans ce classement.'}{' '}
          Top 10 affiché.
        </p>
      )}
      <div className="scroll">
        <table className="ranking-table">
          <thead>
            <tr>
              <th className="rank-position">Rang</th>
              {showMovement && (
                <th className="rank-evolution" title="Évolution depuis le début de la journée">
                  Évol.
                </th>
              )}
              <th>Nom</th>
              <th className="rank-number">
                {mode === 'week' ? 'Activités (sem.)' : 'Activités (total)'}
              </th>
              <th className={'rank-number' + (mode === 'week' ? ' active-score' : '')}>Semaine</th>
              <th className={'rank-number' + (mode === 'total' ? ' active-score' : '')}>Total</th>
              <th className={'rank-number' + (byQuota ? ' active-score' : '')}>Quotas atteints</th>
            </tr>
          </thead>
          <tbody>
            {entries.map(({ row: r, rank }) => (
              <tr
                key={r.id}
                className={[
                  rank <= 3 ? 'medal-row medal-row-' + rank : '',
                  r.id === ownId ? 'ranking-own-row' : ''
                ]
                  .filter(Boolean)
                  .join(' ')}
              >
                <td className="rank-position">
                  <span className={'rank-num rank-' + rank}>{rank}</span>
                </td>
                {showMovement && <td className="rank-evolution">{movement(r) ?? '–'}</td>}
                <td>
                  <span className="rank-identity">
                    {teamRanking && (
                      <Medal icon={r.emblem ?? 'team:neutral'} size={32} showTitle={false} />
                    )}
                    <span>
                      {name(r)}
                      {r.id === ownId && <small className="ranking-own-label">{ownLabel}</small>}
                    </span>
                  </span>
                </td>
                <td className="rank-number rank-count">{fmt(count(r))}</td>
                <td className={'rank-number' + (mode === 'week' ? ' active-score' : '')}>
                  {fmt(Number(r.weekly_points))}
                </td>
                <td className={'rank-number' + (mode === 'total' ? ' active-score' : '')}>
                  {fmt(Number(r.points))}
                </td>
                <td className={'rank-number' + (byQuota ? ' active-score' : '')}>
                  {fmt(Number(r.quota_count))}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {entries.length < sorted.length && (
        <small className="ranking-range">
          {entries[0]?.rank} à {entries.at(-1)?.rank} sur {sorted.length}
        </small>
      )}
    </>
  )
}

// Vector sport pictograms with automatic matching and a generic fallback for custom sports.
const sportPaths: Record<string, ReactNode> = {
  bike: (
    <>
      <circle cx="5.5" cy="17.5" r="4" />
      <circle cx="18.5" cy="17.5" r="4" />
      <path d="m5.5 17.5 5-8 4 8h-9m9 0 4-8h-4m-6-2h4m4-2 2 4" />
      <circle cx="13" cy="4" r="1.5" />
    </>
  ),
  run: (
    <>
      <circle cx="15" cy="4" r="2" />
      <path d="m8 21 4-6-3-3 4-6 4 4h4m-8-4-5 1-3 4m7 4 5 6" />
    </>
  ),
  swim: (
    <>
      <circle cx="17" cy="8" r="2" />
      <path d="m4 14 6-5 5 5m-5-5 4-5 5 1M2 17q2-3 5 0t5 0 5 0 5 0M2 21q2-3 5 0t5 0 5 0 5 0" />
    </>
  ),
  walk: (
    <>
      <circle cx="13" cy="4" r="2" />
      <path d="m9 21 3-7-2-6 3-2 4 5 3 1m-10-4-5 4m7 2 4 7" />
    </>
  ),
  hike: (
    <>
      <path d="m2 21 7-11 4 6 4-7 5 12H2m5-8 2 2 2-2" />
      <circle cx="18" cy="4" r="2" />
    </>
  ),
  row: (
    <>
      <path d="M2 17h20l-4 4H6zM5 17l5-7 4 4 5-6m-7 4 7 8M17 3l3 3-3 2-3-3z" />
      <circle cx="10" cy="6" r="2" />
    </>
  ),
  strength: (
    <>
      <path d="M7 12h10M4 8v8m3-10v12M17 6v12m3-10v8M2 10v4m20-4v4" />
    </>
  ),
  plank: (
    <>
      <circle cx="20" cy="8" r="2" />
      <path d="m18 11-9 4H4l-2 3m15-7 2 6h3M2 21h20" />
    </>
  ),
  squat: (
    <>
      <circle cx="14" cy="4" r="2" />
      <path d="m13 7-5 7 7 3-5 4m-2-7-4 5m9-12 4 5 5-2" />
    </>
  ),
  stretch: (
    <>
      <circle cx="12" cy="4" r="2" />
      <path d="M12 7v7m0-5L4 4m8 5 8-5m-8 10-8 7m8-7 8 7" />
    </>
  ),
  climb: (
    <>
      <circle cx="10" cy="4" r="1.8" />
      <path d="m10 6-2 5 5 4-1 5m-4-9-4 6m6-9 5-4 3 1m-3 5 4 2 3-2M20 2v4m0 9v6M3 4h2M3 21h4" />
    </>
  ),
  yoga: (
    <>
      <circle cx="12" cy="4" r="2" />
      <path d="M12 7v6m0-5-5 5-4 1m9-6 5 5 4 1m-9-1-5 4-3 3h16l-3-3-5-4" />
    </>
  ),
  circuit: (
    <>
      <path d="M20 10a8 8 0 0 0-13-5L4 8m0-5v5h5M4 14a8 8 0 0 0 13 5l3-3m0 5v-5h-5" />
      <path d="m13 7-4 6h4l-1 4 4-6h-4z" />
    </>
  ),
  skate: (
    <>
      <path d="M6 3h8v6l3 3 3 1c1.3.5 2 1.4 2 3v1H4V9l2-6Z" />
      <path d="M7 8h6M6 11h7M7 17v4m11-4v4M2 21h18q2 0 2-2" />
    </>
  ),
  ski: (
    <>
      <circle cx="15" cy="4" r="1.8" />
      <path d="m14 7-5 5 5 3-4 5m-1-8-4 4m9-9 4 4h3m-2-1-3 10M2 19l16 3m-13-1 14 2" />
    </>
  ),
  hockey: (
    <>
      <path d="m15 3-8 16H3v2h6l9-18" />
      <ellipse cx="18" cy="20" rx="3" ry="1.5" />
    </>
  ),
  racket: (
    <>
      <ellipse cx="15" cy="8" rx="6" ry="7" transform="rotate(35 15 8)" />
      <path d="m10 14-7 7m8-16 8 6m-9-2 6 5" />
      <circle cx="4" cy="5" r="2" />
    </>
  ),
  ball: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="M3 12h18M12 3v18M5.5 5.5q12 6 0 13m13-13q-12 6 0 13" />
    </>
  ),
  dance: (
    <>
      <circle cx="13" cy="4" r="2" />
      <path d="m13 7-2 7-7 6m7-6 7 6M12 8 5 4m7 4 7-5" />
    </>
  ),
  bolt: paths.bolt,
  activity: paths.activity
}
export function SportGlyph({ name, size = 21 }: { name: string; size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      {sportPaths[name] ?? sportPaths.activity}
    </svg>
  )
}
export function SportIcon({ label }: { label: string }) {
  return (
    <svg
      className="sport-icon"
      width="21"
      height="21"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      {sportPaths[sportKey(label)]}
    </svg>
  )
}
type TeamBonus = {
  id: string
  label: string
  activity_date: string
  points: number
  kind: 'group' | 'qr' | 'automatic'
}

type TeamSport = {
  rule_id: string
  label: string
  unit: string
  quantity: number
  points: number
}

type TeamMember = {
  id: string
  name: string
  points: number
  weekly_points: number
  group_bonus?: number
  qr_bonus?: number
  automatic_bonus?: number
  bonus_rows?: TeamBonus[]
  activities: TeamSport[]
  activity_hidden?: boolean
}

export type TeamBonusProgress = {
  id: string
  title: string
  threshold: number
  points: number
  frequency: 'once' | 'daily'
  starts_on: string
  ends_on: string
  reached_count?: number
  all_earned?: boolean
  all_earned_before?: boolean
  members: {
    id: string
    name: string
    points: number | null
    earned: boolean | null
    earned_before: boolean | null
    activity_hidden?: boolean
  }[]
}
export type TeamDetails = {
  team_id: string
  emblem?: string
  motto?: string
  mode: string
  max_team_size: number | null
  points: number
  weekly_points: number
  members: TeamMember[]
  collective_bonuses?: import('./collective-bonuses').CollectiveCard[]
  collective_bonus_points?: number
  collective_weekly_points?: number
  bonus_progress?: TeamBonusProgress[]
  activity_count?: number
  active_days?: number
  sports_count?: number
  weekly_totals?: { week: string; sport_points: number; bonus_points: number }[]
  honors?: import('./RecentSuccesses').Honor[]
  success_catalog?: import('./RecentSuccesses').SuccessCatalog[]
}

export function initials(name: string) {
  return (
    name
      .trim()
      .split(/\s+/)
      .slice(0, 2)
      .map((word) => word[0] ?? '')
      .join('')
      .toUpperCase() || '?'
  )
}

const bonusKindLabels: Record<TeamBonus['kind'], string> = {
  group: 'Groupe',
  qr: 'Activité bonus',
  automatic: 'Automatique'
}

function MemberBonuses({ member, expanded }: { member: TeamMember; expanded: boolean }) {
  const bonuses = member.bonus_rows
  // Older API responses provide totals but not named bonus rows.
  const total = bonuses
    ? bonuses.reduce((sum, bonus) => sum + Number(bonus.points), 0)
    : Number(member.group_bonus ?? 0) +
      Number(member.qr_bonus ?? 0) +
      Number(member.automatic_bonus ?? 0)

  if (total <= 0 && !bonuses?.length) {
    return <small className="member-no-bonus">Aucun bonus cette semaine.</small>
  }

  return (
    <div className="member-bonuses">
      <div className="member-bonus-heading">
        <span className="member-bonus-caption">
          <Glyph name="bolt" size={13} />
          <span>Total des bonus de la semaine</span>
        </span>
        <strong className="member-bonus-total">+{fmt(total)} pts</strong>
      </div>
      {expanded && !!bonuses?.length && (
        <div className="member-bonus-details">
          {bonuses.map((bonus) => (
            <div className="member-bonus-row" key={bonus.kind + '|' + bonus.id}>
              <div>
                <span className="member-bonus-label">{bonus.label}</span>
                <small>
                  {bonus.activity_date} · {bonusKindLabels[bonus.kind]}
                </small>
              </div>
              <span className="member-bonus-points">+{fmt(Number(bonus.points))} pts</span>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}

function MemberActivities({ activities }: { activities: TeamSport[] }) {
  return (
    <div className="member-activities">
      {activities.length ? (
        orderSports(activities).map((activity) => (
          <div className="member-activity" key={activity.rule_id}>
            <span className="sport-name">
              <SportIcon label={activity.label} />
              {activity.label} : {fmt(Number(activity.quantity))} {activity.unit}
            </span>
            <strong>{fmt(Number(activity.points))} pts</strong>
          </div>
        ))
      ) : (
        <p>Aucune activité sportive cette semaine.</p>
      )}
    </div>
  )
}

type MemberCardProps = {
  member: TeamMember
  own: boolean
  expanded: boolean
  onProfile?: (id: string) => void
}

function MemberCard({ member, own, expanded, onProfile }: MemberCardProps) {
  const name = member.name + (own ? ' (toi)' : '')

  return (
    <article className="team-member">
      <div className="member-heading">
        <span className="team-avatar">{initials(member.name)}</span>
        <div className="member-name">
          {onProfile ? (
            <button
              type="button"
              className="link profile-link"
              onClick={() => onProfile(member.id)}
            >
              {name}
            </button>
          ) : (
            <strong>{name}</strong>
          )}
          <small>{fmt(Number(member.points))} pts au total</small>
        </div>
        <div className="member-points">
          <strong>{fmt(Number(member.weekly_points))} pts</strong>
          <small>cette semaine</small>
        </div>
      </div>
      {member.activity_hidden ? (
        <p className="sub">Activités privées.</p>
      ) : (
        <>
          {expanded && <MemberActivities activities={member.activities} />}
          <MemberBonuses member={member} expanded={expanded} />
        </>
      )}
    </article>
  )
}

function TeamBonusProgressPanel({ bonuses }: { bonuses: TeamBonusProgress[] }) {
  if (!bonuses.length) return null
  return (
    <div className="team-bonus-progress">
      <h3 className="section-title section-title-gold">
        <Glyph name="bolt" />
        Objectifs bonus de l’équipe
      </h3>
      {bonuses.map((b) => {
        const goal = Number(b.threshold),
          reached =
            b.reached_count ??
            b.members.filter((m) => !m.activity_hidden && Number(m.points) >= goal).length
        const earned = b.all_earned ?? (b.members.length >= 2 && b.members.every((m) => m.earned))
        const earnedBefore =
          b.frequency === 'once' &&
          (b.all_earned_before ??
            (b.members.length >= 2 && b.members.every((m) => m.earned_before)))
        return (
          <article className="team-bonus-progress-card" key={b.id}>
            <div className="section-heading">
              <h4>{b.title}</h4>
              <strong className="member-bonus-points">+{fmt(Number(b.points))} pts / membre</strong>
            </div>
            <p className="sub">
              {fmt(goal)} pts sportifs par membre · {formatDateRange(b.starts_on, b.ends_on)}
            </p>
            <div className="section-heading">
              <strong>
                {reached} / {b.members.length} membres ont atteint l’objectif
              </strong>
              {earned ? (
                <span className="team-bonus-complete">
                  <Glyph name="check" size={16} /> Bonus obtenu
                </span>
              ) : earnedBefore ? (
                <span className="team-bonus-complete">
                  <Glyph name="check" size={16} /> Déjà obtenu
                </span>
              ) : null}
            </div>
            {b.members.length < 2 && (
              <p className="sub">Au moins deux membres sont nécessaires pour obtenir ce bonus.</p>
            )}
            {b.members.map((m) =>
              m.activity_hidden ? (
                <p className="sub" key={m.id}>
                  {m.name} · Progression privée
                </p>
              ) : (
                <div className="team-bonus-member-progress" key={m.id}>
                  <div>
                    <span>
                      {m.name}
                      {Number(m.points) >= goal && <Glyph name="check" size={15} />}
                    </span>
                    <strong>
                      {fmt(Number(m.points))} / {fmt(goal)} pts
                    </strong>
                  </div>
                  <Progress
                    value={Number(m.points)}
                    limit={goal}
                    label={m.name + ' : progression vers ' + b.title}
                  />
                </div>
              )
            )}
          </article>
        )
      })}
    </div>
  )
}

type TeamOverviewProps = {
  details: TeamDetails
  userId: string
  chart?: ReactNode
  collective?: ReactNode
  onProfile?: (id: string) => void
}

export function TeamOverview({ details, userId, chart, collective, onProfile }: TeamOverviewProps) {
  const [expanded, setExpanded] = useState(false)
  const teamLabel = details.mode === 'average' ? 'MOYENNE DE L’ÉQUIPE' : 'TOTAL DE L’ÉQUIPE'

  return (
    <div className="team-overview">
      <div className="team-summary">
        <div>
          <small>{teamLabel}</small>
          <strong>{fmt(Number(details.points))} pts</strong>
          <p>{fmt(Number(details.weekly_points))} pts pour la semaine affichée</p>
        </div>
        <div>
          <small>MEMBRES</small>
          <strong>
            {details.members.length}
            {details.max_team_size != null ? ' / ' + details.max_team_size : ''}
          </strong>
        </div>
      </div>

      {collective}
      <TeamBonusProgressPanel bonuses={details.bonus_progress ?? []} />
      {chart}

      <div className="section-heading team-section-heading team-members-heading">
        <h3>Membres de l’équipe</h3>
        <button
          type="button"
          className="link"
          aria-expanded={expanded}
          onClick={() => setExpanded((value) => !value)}
        >
          {expanded ? 'Masquer les activités' : 'Afficher les activités'}
        </button>
      </div>
      {details.members.map((member) => (
        <MemberCard
          key={member.id}
          member={member}
          own={member.id === userId}
          expanded={expanded}
          onProfile={onProfile}
        />
      ))}
    </div>
  )
}
