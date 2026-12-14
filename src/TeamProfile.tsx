import { useEffect, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
import { TeamIdentity, TeamCollective } from './TeamUpgrade'
import { Glyph, initials } from './ui'
import type { TeamDetails } from './ui'
type Profile = Omit<TeamDetails, 'members' | 'collective_bonuses' | 'bonus_progress'> & {
  name: string
  emblem: string
  motto?: string
  members: { id: string; name: string; points: number; weekly_points: number }[]
  visible_collective_awards: { id: string; title: string; points: number; activity_date: string }[]
}
const formatter = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 })
const fmt = (n: number) => formatter.format(Number(n))
export default function TeamProfile({
  cid,
  teamId,
  week,
  currentWeek,
  onWeek,
  onProfile,
  onBack,
  onOwn,
  own,
  finished,
  onFinalRanking
}: {
  cid: string
  teamId: string
  week: string
  currentWeek: string
  onWeek: (w: string) => void
  onProfile: (id: string) => void
  onBack: () => void
  onOwn: () => void
  own: boolean
  finished: boolean
  onFinalRanking: () => void
}) {
  const [data, setData] = useState<Profile | null>(null)
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(true)
  const [reload, setReload] = useState(0)
  useEffect(() => {
    const controller = new AbortController()
    setLoading(true)
    setError('')
    setData(null)
    async function load() {
      try {
        if (!db) throw Error('Supabase non configuré')
        const { data, error } = await readWithTimeout(
          db.rpc('team_profile', { p_challenge: cid, p_team: teamId, p_week: week }),
          20000,
          controller.signal
        )
        if (error) throw error
        if (!data) throw Error('Profil d’équipe non accessible.')
        if (!controller.signal.aborted) setData(data as Profile)
      } catch (e) {
        if (!controller.signal.aborted)
          setError(
            e instanceof Error
              ? e.message
              : typeof e === 'object' && e && 'message' in e
                ? String(e.message)
                : String(e)
          )
      } finally {
        if (!controller.signal.aborted) setLoading(false)
      }
    }
    void load()
    return () => controller.abort()
  }, [cid, teamId, week, reload])
  return (
    <section className="public-team-profile">
      <div className="section-heading team-section-heading">
        <button type="button" className="link" style={{ marginLeft: 0 }} onClick={onBack}>
          ← Retour aux classements
        </button>
        {own && (
          <button type="button" className="link" onClick={onOwn}>
            Mon équipe
          </button>
        )}
      </div>
      {loading ? (
        <p role="status">Chargement du profil d’équipe…</p>
      ) : error ? (
        <p role="alert" className="admin-error">
          {error}{' '}
          <button type="button" className="link" onClick={() => setReload((v) => v + 1)}>
            Réessayer
          </button>
        </p>
      ) : (
        data && (
          <>
            <TeamIdentity
              team={{
                name: data.name,
                members: data.members.length,
                emblem: data.emblem,
                motto: data.motto
              }}
              members={data.members}
              editable={false}
              disabled={true}
              onSave={() => {}}
              onProfile={onProfile}
            />
            <label>
              Semaine affichée (lundi)
              <input
                type="date"
                value={week}
                onChange={(e) => {
                  if (e.target.value) onWeek(e.target.value)
                }}
              />
            </label>
            <div className="team-summary">
              <div>
                <small>
                  {data.mode === 'average' ? 'MOYENNE DE L’ÉQUIPE' : 'TOTAL DE L’ÉQUIPE'}
                </small>
                <strong>{fmt(data.points)} pts</strong>
                <p>{fmt(data.weekly_points)} pts pour la semaine affichée</p>
              </div>
              <div>
                <small>MEMBRES</small>
                <strong>
                  {data.members.length}
                  {data.max_team_size != null ? ' / ' + data.max_team_size : ''}
                </strong>
              </div>
            </div>
            <TeamCollective
              details={data}
              week={week}
              currentWeek={currentWeek}
              onWeek={onWeek}
              onProfile={onProfile}
              readOnly
              finished={finished}
              onRanking={onFinalRanking}
            />
            {!!data.visible_collective_awards?.length && (
              <div className="team-stat-block">
                <div className="section-heading team-section-heading">
                  <h3>Bonus collectifs obtenus</h3>
                  <strong>
                    +{fmt(data.visible_collective_awards.reduce((s, b) => s + Number(b.points), 0))}{' '}
                    pts
                  </strong>
                </div>
                <ul className="success-list">
                  {data.visible_collective_awards.map((b) => (
                    <li className="success-row" key={b.id}>
                      <span className="feed-icon feed-bonus">
                        <Glyph name="team" size={20} />
                      </span>
                      <div className="success-detail">
                        <strong>{b.title}</strong>
                        <small>{b.activity_date}</small>
                      </div>
                      <strong className="success-points">+{fmt(b.points)} pts</strong>
                    </li>
                  ))}
                </ul>
              </div>
            )}
            <h3 className="team-members-title">Membres de l’équipe</h3>
            {data.members.length ? (
              <div className="public-team-members">
                {data.members.map((m) => (
                  <div className="team-member public-team-member" key={m.id}>
                    <button
                      type="button"
                      className="team-avatar team-avatar-link"
                      aria-label={'Voir le profil de ' + m.name}
                      onClick={() => onProfile(m.id)}
                    >
                      {initials(m.name)}
                    </button>
                    <button
                      type="button"
                      className="link profile-link"
                      onClick={() => onProfile(m.id)}
                    >
                      {m.name}
                    </button>
                    <div className="member-points">
                      <strong>{fmt(m.points)} pts</strong>
                      <small>{fmt(m.weekly_points)} pts · sem.</small>
                    </div>
                  </div>
                ))}
              </div>
            ) : (
              <p className="sub">Aucun membre.</p>
            )}
          </>
        )
      )}
    </section>
  )
}
