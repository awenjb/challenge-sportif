import { formatDateRange } from './portal-utils.mjs'
import { useState } from 'react'
import { Glyph, initials, Progress } from './ui'
import { collectiveCondition, collectiveParticipationLabel } from './collective-bonuses'
import type { CollectiveCard } from './collective-bonuses'
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
const short = (s: string) => s.slice(8, 10) + '/' + s.slice(5, 7)
export default function CollectiveBonusPanel({
  cards,
  total,
  weekly,
  onProfile
}: {
  cards: CollectiveCard[]
  total: number
  weekly: number
  onProfile: (id: string) => void
}) {
  const [show, setShow] = useState(true)
  if (!cards.length && total === 0) return null
  return (
    <section className="team-stat-block collective-bonuses">
      <div className="section-heading team-section-heading">
        <h3>
          <Glyph name="bolt" size={19} /> Bonus collectifs
        </h3>
        <button
          type="button"
          className="link"
          aria-expanded={show}
          onClick={() => setShow((v) => !v)}
        >
          {show ? 'Masquer les bonus' : 'Afficher les bonus'}
        </button>
      </div>
      <div className="collective-bonus-totals">
        <strong>+{fmt(total)} pts</strong>
        <small>pour l’équipe · +{fmt(weekly)} pts pour la semaine affichée</small>
      </div>
      {show && (
        <>
          {!cards.length && (
            <p className="sub">Aucun bonus collectif visible pour cette semaine.</p>
          )}
          {cards.map((b) => {
            const sizeOnly = b.criterion === 'team_size'
            const achieved = sizeOnly
              ? Number(b.team_size ?? b.members.length)
              : (b.achieved_count ?? b.members.filter((m) => m.complete).length)
            const required = Number(b.required_members ?? Math.max(2, b.members.length))
            return (
              <article className="collective-bonus-card" key={b.id + '|' + b.bucket}>
                <div className="section-heading team-section-heading">
                  <h4>{b.title}</h4>
                  <strong className="member-bonus-points">+{fmt(Number(b.points))} pts</strong>
                </div>
                <p>
                  {sizeOnly || b.criterion === 'same_day'
                    ? 'Condition de l’équipe : '
                    : 'Condition par membre : '}
                  {collectiveCondition(
                    b.criterion,
                    Number(b.threshold),
                    b.sport,
                    b.unit
                  ).toLocaleLowerCase('fr-CA')}
                  .
                </p>
                {!sizeOnly && (
                  <p>
                    <strong>
                      {collectiveParticipationLabel(b.participation_mode, b.minimum_members)}
                    </strong>{' '}
                    · {required} membre{required !== 1 ? 's' : ''} requis sur {b.members.length}
                  </p>
                )}
                {b.description && <p className="sub">{b.description}</p>}
                <small>
                  {b.frequency === 'daily'
                    ? short(b.bucket)
                    : b.frequency === 'weekly' || b.criterion === 'weekly_days'
                      ? 'Semaine du ' + short(b.bucket)
                      : formatDateRange(short(b.starts_on), short(b.ends_on))}{' '}
                  ·{' '}
                  {b.frequency === 'once'
                    ? 'Une fois sur la période'
                    : b.frequency === 'weekly'
                      ? 'Une fois par semaine'
                      : 'Une fois par jour'}
                </small>
                {b.earned_on ? (
                  <p className="team-bonus-complete">
                    <Glyph name="check" size={16} /> Bonus obtenu le {short(b.earned_on)} ·{' '}
                    {achieved} membres sur {required} requis
                  </p>
                ) : sizeOnly ? (
                  <div className="collective-bonus-members">
                    <Progress value={achieved} limit={required} label="Taille de l’équipe" />
                    <small>
                      {achieved} / {required} membres inscrits dans l’équipe.
                    </small>
                  </div>
                ) : (
                  <>
                    <div className="collective-bonus-members">
                      {b.members.map((m) => (
                        <div className="collective-bonus-member" key={m.id}>
                          <button
                            type="button"
                            className="team-avatar team-avatar-link"
                            title={m.name}
                            aria-label={'Voir le profil de ' + m.name}
                            onClick={() => onProfile(m.id)}
                          >
                            {initials(m.name)}
                          </button>
                          {m.activity_hidden ? (
                            <div>
                              <small>{m.name} · Progression privée</small>
                            </div>
                          ) : (
                            <>
                              <div>
                                <small>{m.name}</small>
                                <Progress
                                  value={Number(m.progress)}
                                  limit={Number(b.threshold)}
                                  label={'Progression de ' + m.name}
                                />
                              </div>
                              <small>
                                {fmt(Math.min(Number(m.progress), Number(b.threshold)))}/
                                {fmt(Number(b.threshold))}
                              </small>
                              {m.complete && <Glyph name="check" size={17} />}
                            </>
                          )}
                        </div>
                      ))}
                    </div>
                    <small>
                      {achieved} / {required} membres requis ont rempli la condition.
                      {required > b.members.length ? ' L’équipe n’a pas assez de membres.' : ''}
                    </small>
                  </>
                )}
              </article>
            )
          })}
        </>
      )}
    </section>
  )
}
