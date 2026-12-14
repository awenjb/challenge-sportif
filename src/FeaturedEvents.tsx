import { formatDateRange } from './portal-utils.mjs'
import { Glyph } from './ui'
import { progressConditions } from './AutomaticBonusAdmin'
import type { BonusCriterion } from './automatic-bonus.mjs'

export type FeaturedBonus = {
  id: string
  kind: 'qr' | 'automatic' | 'group'
  title: string
  description: string
  points: number
  starts_on: string
  ends_on: string
  sport: string | null
  unit: string | null
  min_quantity: number | null
  weekdays: number[] | null
  frequency: 'once' | 'daily' | 'weekly'
  min_members: number | null
  weekly_limit?: number | null
  criterion?: BonusCriterion
  threshold?: number
  selected_sports?: string[]
}

const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
const days = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.']

function conditions(bonus: FeaturedBonus) {
  if (bonus.kind === 'group')
    return (
      'Maximum ' +
      (bonus.weekly_limit ?? 1) +
      ' fois par semaine (un bonus par jour) · au moins ' +
      bonus.min_members +
      ' autres coéquipiers'
    )
  if (bonus.kind === 'qr') return 'Une fois par participant · QR code fourni par l’organisation'
  const progress = progressConditions(bonus.criterion, bonus.threshold, bonus.frequency)
  if (progress)
    return (
      progress + (bonus.selected_sports?.length ? ' · ' + bonus.selected_sports.join(', ') : '')
    )
  const sport = bonus.sport ?? 'Tous les sports'
  const minimum =
    Number(bonus.min_quantity) > 0
      ? ' · minimum ' + fmt(Number(bonus.min_quantity)) + ' ' + (bonus.unit ?? '') + ' par jour'
      : ''
  const schedule =
    bonus.weekdays?.length === 7
      ? 'Tous les jours'
      : days.filter((_, i) => bonus.weekdays?.includes(i + 1)).join(', ')
  return [
    sport + minimum,
    schedule,
    bonus.frequency === 'daily'
      ? bonus.weekdays?.length === 1
        ? 'Une fois par semaine'
        : 'Une fois par jour admissible'
      : 'Une fois sur la période'
  ]
    .filter(Boolean)
    .join(' · ')
}

export default function FeaturedEvents({
  bonuses,
  today,
  onRules
}: {
  bonuses: FeaturedBonus[]
  today: string
  onRules: () => void
}) {
  if (!bonuses.length) return null
  return (
    <section className="featured-events">
      <div className="featured-events-heading">
        <h2>
          <Glyph name="calendar" size={22} /> Événements
        </h2>
        <button type="button" className="link" onClick={onRules}>
          Tous les bonus
        </button>
      </div>
      <div className="featured-events-grid">
        {bonuses.map((bonus) => (
          <article className="featured-event" key={bonus.kind + '|' + bonus.id}>
            <div className="featured-event-heading">
              <div>
                <small>
                  {bonus.starts_on > today ? 'À venir' : 'En cours'} ·{' '}
                  {bonus.kind === 'group'
                    ? 'Groupe'
                    : bonus.kind === 'automatic'
                      ? 'Automatique'
                      : 'Activité bonus'}
                </small>
                <h3>{bonus.title}</h3>
              </div>
              <strong>+{fmt(Number(bonus.points))} pts</strong>
            </div>
            <small>{formatDateRange(bonus.starts_on, bonus.ends_on)}</small>
            {bonus.description && <p>{bonus.description}</p>}
            <p>{conditions(bonus)}</p>
          </article>
        ))}
      </div>
    </section>
  )
}
