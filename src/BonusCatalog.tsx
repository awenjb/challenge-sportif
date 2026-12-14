import { formatDateRange } from './portal-utils.mjs'
import { Glyph } from './ui'
import type { AutomaticBonusRule } from './automatic-bonus.mjs'
import type { QRBonusOffer } from './EarnedBonusTags'
import { collectiveCondition, collectiveParticipationLabel } from './collective-bonuses'
import type {
  CollectiveCriterion,
  CollectiveFrequency,
  CollectiveParticipation
} from './collective-bonuses'
export type CollectiveOffer = {
  id: string
  title: string
  description: string
  criterion: CollectiveCriterion
  threshold: number
  points: number
  starts_on: string
  ends_on: string
  weekdays: number[]
  frequency: CollectiveFrequency
  sport: string | null
  unit: string | null
  participation_mode: CollectiveParticipation
  minimum_members: number
}
type Sport = { id: string; label: string; unit: string }
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
const days = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche']
const schedule = (weekdays: number[]) =>
  weekdays.length === 7
    ? 'Tous les jours'
    : days.filter((_, i) => weekdays.includes(i + 1)).join(', ')
const period = (b: { starts_on: string; ends_on: string }) =>
  formatDateRange(b.starts_on, b.ends_on)
const count = (n: number, s: string) => fmt(n) + ' ' + s + (n === 1 ? '' : 's')
function personalCondition(b: AutomaticBonusRule, sports: Sport[]) {
  const n = Number(b.threshold ?? 1),
    labels = (b.selected_rule_ids ?? [])
      .map((id) => sports.find((s) => s.id === id)?.label)
      .filter(Boolean)
      .join(', ')
  switch (b.criterion) {
    case 'weekly_days':
      return (
        'Déclare au moins une activité sportive pendant ' +
        count(n, 'jour') +
        (n === 1 ? ' distinct' : ' distincts') +
        ' de la même semaine. Plusieurs activités le même jour ne comptent que pour un jour.'
      )
    case 'streak':
      return (
        'Déclare au moins une activité chaque jour pendant ' +
        count(n, 'jour') +
        (n === 1 ? ' consécutif.' : ' consécutifs.')
      )
    case 'weekly_diversity':
      return (
        'Déclare au moins une activité dans ' +
        count(n, 'sport') +
        (n === 1 ? ' différent' : ' différents') +
        ' au cours de la même semaine.'
      )
    case 'daily_diversity':
      return (
        'Déclare au moins une activité dans ' +
        count(n, 'sport') +
        (n === 1 ? ' différent' : ' différents') +
        ' à la même date. Les sports effectués sur des jours différents ne se cumulent pas pour ce bonus.'
      )
    case 'event_diversity':
      return (
        'Déclare au moins une activité dans ' +
        count(n, 'sport') +
        (n === 1 ? ' différent' : ' différents') +
        ' au cours de la période indiquée. Chaque sport ne compte qu’une fois.'
      )
    case 'weekly_points':
      return (
        'Accumule au moins ' +
        fmt(n) +
        ' points sportifs au cours de la même semaine, sans compter les bonus.'
      )
    case 'team_points':
      return (
        'Chaque membre de ton équipe doit accumuler au moins ' +
        fmt(n) +
        ' points sportifs au cours de la même semaine, sans compter les bonus. Minimum deux membres. Les points du bonus sont attribués à chacun.'
      )
    case 'weekly_quotas':
    case 'half_quotas':
      return (
        'Atteins ' +
        (b.criterion === 'half_quotas' ? 'au moins la moitié (50 %)' : 'la totalité (100 %)') +
        ' du quota hebdomadaire de ' +
        count(n, 'sport') +
        (n === 1 ? ' différent' : ' différents') +
        '. Les quantités s’additionnent par sport du lundi au dimanche.'
      )
    case 'selected_count':
      return (
        'Déclare ' +
        count(n, 'activité') +
        ' parmi les sports admissibles dans la même semaine. Les activités peuvent appartenir au même sport.' +
        (labels ? ' Sports admissibles : ' + labels + '.' : '')
      )
    default:
      return (
        'Déclare au moins une activité ' +
        (b.sport ? 'de ' + b.sport : 'sportive, peu importe le sport') +
        (Number(b.min_quantity) > 0
          ? ' et cumule au moins ' +
            fmt(Number(b.min_quantity)) +
            ' ' +
            (b.unit ?? '') +
            ' dans la journée'
          : '') +
        '.' +
        (b.weekdays.length !== 7 ? ' Jour(s) admissible(s) : ' + schedule(b.weekdays) + '.' : '')
      )
  }
}
function personalFrequency(b: AutomaticBonusRule) {
  if (b.frequency === 'once') return 'Une fois sur la période'
  if (b.criterion === 'streak') return 'Une fois par série complète, sans chevauchement'
  if (!b.criterion || b.criterion === 'activity')
    return b.weekdays.length === 1
      ? 'Une fois par semaine, le ' + schedule(b.weekdays)
      : 'Une fois par jour admissible'
  return 'Une fois par semaine (lundi au dimanche)'
}
export default function BonusCatalog({
  automatic,
  collective,
  qr,
  sports,
  groupPoints,
  groupMinimum,
  groupLimit,
  today,
  closed,
  ready,
  loading
}: {
  automatic: AutomaticBonusRule[]
  collective: CollectiveOffer[]
  qr: QRBonusOffer[]
  sports: Sport[]
  groupPoints: number
  groupMinimum: number
  groupLimit: number
  today: string
  closed: boolean
  ready: boolean
  loading: boolean
}) {
  const active = automatic.filter((b) => b.enabled && b.ends_on >= today)
  const offer = (
    kind: string,
    icon: 'bolt' | 'team' | 'check',
    title: string,
    points: number,
    team = false
  ) => (
    <div className="bonus-offer-heading">
      <span className="bonus-offer-icon">
        <Glyph name={icon} size={19} />
      </span>
      <div>
        <small>{kind}</small>
        <h3>{title}</h3>
      </div>
      <strong>
        +{fmt(Number(points))} pts{team && <small>équipe</small>}
      </strong>
    </div>
  )
  return (
    <div className="bonus-catalog" id="bonus-catalog">
      <h2 id="bonus-catalog-heading" tabIndex={-1} className="section-title section-title-gold">
        <Glyph name="bolt" />
        Bonus possibles
      </h2>
      {closed ? (
        <p>Cette édition n’est plus ouverte aux nouveaux bonus.</p>
      ) : (
        <>
          <p>
            Les bonus personnels et de groupe s’ajoutent à ton score individuel. Les bonus
            collectifs s’ajoutent une seule fois au score de l’équipe. Les semaines commencent le
            lundi; les bonus peuvent se cumuler.
          </p>
          {loading && (
            <p className="sub" role="status">
              Chargement des autres bonus…
            </p>
          )}
          {ready && groupPoints <= 0 && !active.length && !qr.length && !collective.length ? (
            <p>Aucun bonus disponible actuellement.</p>
          ) : (
            <>
              {(groupPoints > 0 || active.length > 0 || qr.length > 0) && (
                <>
                  <h3 className="bonus-category-title">Bonus individuels</h3>
                  <div className="bonus-catalog-grid">
                    {groupPoints > 0 && (
                      <article className="bonus-offer">
                        {offer('Groupe', 'team', 'Bonus de groupe', groupPoints)}
                        <p className="bonus-condition">
                          Déclare une activité avec au moins {groupMinimum} autre
                          {groupMinimum === 1 ? '' : 's'} coéquipier{groupMinimum === 1 ? '' : 's'}{' '}
                          (au moins {groupMinimum + 1} personnes au total). Sélectionne les
                          coéquipiers présents lors de la déclaration.
                        </p>
                        <p>
                          <strong>Fréquence :</strong> {groupLimit} fois au maximum par semaine, un
                          bonus par jour. Chaque participant admissible reçoit ses points.
                        </p>
                      </article>
                    )}
                    {active.map((b) => (
                      <article key={b.id} className="bonus-offer">
                        {offer('Automatique', 'bolt', b.title, b.points)}
                        <p className="bonus-condition">{personalCondition(b, sports)}</p>
                        <p>
                          <strong>Fréquence :</strong> {personalFrequency(b)}.
                        </p>
                        <p>
                          <strong>Période :</strong> {period(b)}
                          {b.starts_on !== b.ends_on && b.starts_on > today ? ' · À venir' : ''}
                        </p>
                      </article>
                    ))}
                    {qr.map((b) => (
                      <article key={b.id} className="bonus-offer">
                        {offer(
                          'Activité bonus' + (b.claimed ? ' · Obtenu' : ''),
                          'check',
                          b.title,
                          b.points
                        )}
                        {b.description && <p className="bonus-condition">{b.description}</p>}
                        <p>
                          Scanne le QR code fourni par le responsable du challenge pour réclamer le
                          bonus.
                        </p>
                        <p>
                          <strong>Fréquence :</strong> Une fois par participant.
                        </p>
                        <p>
                          <strong>Période :</strong> {period(b)}
                        </p>
                      </article>
                    ))}
                  </div>
                </>
              )}
              {collective.length > 0 && (
                <>
                  <h3 className="bonus-category-title">Bonus collectifs d’équipe</h3>
                  <div className="bonus-catalog-grid">
                    {collective.map((b) => (
                      <article className="bonus-offer" key={b.id}>
                        {offer('Collectif', 'team', b.title, b.points, true)}
                        {b.description && <p className="bonus-condition">{b.description}</p>}
                        <p>
                          <strong>Condition :</strong>{' '}
                          {collectiveCondition(b.criterion, Number(b.threshold), b.sport, b.unit)}.
                        </p>
                        {b.criterion !== 'team_size' && (
                          <p>
                            <strong>Participation :</strong>{' '}
                            {collectiveParticipationLabel(b.participation_mode, b.minimum_members)}{' '}
                            (au moins deux membres).
                          </p>
                        )}
                        <p>
                          <strong>Fréquence :</strong>{' '}
                          {b.frequency === 'weekly'
                            ? 'Une fois par semaine'
                            : b.frequency === 'daily'
                              ? 'Une fois par jour'
                              : 'Une fois sur la période'}
                          .
                        </p>
                        {b.weekdays.length !== 7 && (
                          <p>
                            <strong>Jours :</strong> {schedule(b.weekdays)}.
                          </p>
                        )}
                        <p>
                          <strong>Période :</strong> {period(b)}
                          {b.starts_on !== b.ends_on && b.starts_on > today ? ' · À venir' : ''}
                        </p>
                      </article>
                    ))}
                  </div>
                </>
              )}
            </>
          )}
        </>
      )}
    </div>
  )
}
