// Administration d’une édition. Les droits restent vérifiés côté base.
import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useState } from 'react'
import type { FormEvent } from 'react'
import { db } from './supabase'
import { err, rpc, emptyPage, Pager } from './admin-common'
import ProgramAdmin, { ProgramCreate } from './ProgramAdmin'
import { rulePoints } from './scoring.mjs'
import { Glyph, SportIcon, Status } from './ui'
import { EventAccessEditor, EventEmblemEditor } from './EventPortal'
import { EventRegulationEditor } from './EventRegulation'
import type { EventCard } from './EventPortal'
import { BonusAdmin } from './BonusActivities'
import AutomaticBonusAdmin from './AutomaticBonusAdmin'
import CollectiveBonusAdmin from './CollectiveBonusAdmin'
import SuccessAdmin from './SuccessAdmin'
import { FeatureToggle } from './BonusFeatureToggle'
import { orderSports } from './sports-order.mjs'
import EventTemplateWizard, {
  EventIdentityEditor,
  EventTemplateSave,
  EventValidation
} from './EventTemplates'
import OrganizerTools, {
  useOrganizerPermissions,
  ModeratorPanel,
  EventAudit
} from './OrganizerTools'
type Challenge = EventCard & {
  max_team_size?: number | null
  team_scoring?: string
  group_bonus_points?: number
  group_bonus_min_members?: number
  group_bonus_featured?: boolean
  group_bonus_weekly_limit?: number
}
type Rule = {
  id: string
  label: string
  unit: string
  units_per_point: number
  full_rate_limit: number | null
  excess_rate: number
  second_rate_limit?: number | null
  final_rate?: number
  weekly_points_cap?: number | null
  rounding?: 'none' | 'floor' | 'nearest'
}
type Member = {
  user_id: string
  team_id: string | null
  display_name: string
  suspended: boolean
  points: number
  weekly_points: number
}
type Team = { id: string; name: string; invite_code: string }
type Activity = {
  id: string
  user_id: string
  display_name: string
  rule_id: string
  label: string
  unit: string
  activity_date: string
  quantity: number
}
type Rank = { name: string; points: number; weekly_points: number }
type Snapshot = {
  challenge: Challenge
  rules: Rule[]
  teams: Team[]
  members: Member[]
  activity_count: number
  individual: Rank[]
  team_ranks: Rank[]
}
type Page<T> = { rows: T[]; total: number }
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
export default function AdminPanel({
  cid,
  week,
  onChange,
  globalAdmin,
  editions,
  onDraftCreated
}: {
  cid: string
  week: string
  onChange: () => Promise<void>
  globalAdmin: boolean
  editions: Challenge[]
  onDraftCreated: (id: string) => Promise<void>
}) {
  const [tab, setTab] = useState(
    !cid && globalAdmin
      ? 'Créer un événement'
      : editions.find((e) => e.id === cid)?.event_type === 'program'
        ? 'Programme'
        : editions.find((e) => e.id === cid)?.status === 'draft'
          ? 'Paramètres'
          : 'Vue générale'
  )
  const [creationType, setCreationType] = useState<'challenge' | 'program'>('challenge')
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null)
  const [loadedSection, setLoadedSection] = useState<string | null>(null)
  const [acts, setActs] = useState<Page<Activity>>(emptyPage)
  const [ao, setAo] = useState(0)
  const [filter, setFilter] = useState('')
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState('')
  const [error, E] = useState('')
  const [revision, setRevision] = useState(0)
  const [snapshotError, setSnapshotError] = useState('')
  const [snapshotLoading, setSnapshotLoading] = useState(false)
  const [retry, Retry] = useState(0)
  const snapshotSection =
    tab === 'Barèmes'
      ? 'rules'
      : tab === 'Activités'
        ? 'activities'
        : tab === 'Équipes'
          ? 'scores'
          : null
  const needsSnapshot = snapshotSection !== null
  const needsEdition =
    tab === 'Paramètres' ||
    tab === 'Bonus' ||
    tab === 'Succès' ||
    (globalAdmin && tab === 'Créer un événement')
  const edition = editions.find((e) => e.id === cid) ?? null
  const isProgram = edition?.event_type === 'program'
  const permissions = useOrganizerPermissions(cid, globalAdmin, revision)
  const editionLoading = false,
    editionError = ''
  const snapshotWeek = snapshotSection === 'scores' ? week : '1970-01-05'
  useEffect(() => {
    let alive = true
    if (!needsSnapshot || !cid || !db) {
      setSnapshotLoading(false)
      return
    }
    const controller = new AbortController()
    setSnapshot(null)
    setSnapshotError('')
    setSnapshotLoading(true)
    const timer = window.setTimeout(() => {
      if (alive) {
        alive = false
        controller.abort()
        setSnapshotLoading(false)
        setSnapshotError('Le chargement des données a pris trop de temps. Réessaie.')
      }
    }, 20000)
    void (async () => {
      try {
        const { data, error } = await db!
          .rpc('admin_panel_snapshot', {
            p_challenge: cid,
            p_week: snapshotWeek,
            p_section: snapshotSection
          })
          .abortSignal(controller.signal)
        if (error) throw error
        if (!data) throw Error('Données de l’édition introuvables')
        if (alive) {
          setSnapshot(data as Snapshot)
          setLoadedSection(snapshotSection)
        }
      } catch (e) {
        if (alive) setSnapshotError(err(e))
      } finally {
        window.clearTimeout(timer)
        if (alive) setSnapshotLoading(false)
      }
    })()
    return () => {
      alive = false
      window.clearTimeout(timer)
      controller.abort()
    }
  }, [cid, snapshotWeek, snapshotSection, revision, retry])
  useEffect(() => {
    let alive = true
    setActs(emptyPage)
    if (cid && tab === 'Activités')
      rpc<Page<Activity>>('admin_activities', {
        p_challenge: cid,
        p_offset: ao,
        p_user: filter || null
      })
        .then((x) => {
          if (alive) setActs(x)
        })
        .catch((e) => {
          if (alive) E(err(e))
        })
    return () => {
      alive = false
    }
  }, [cid, tab, ao, filter, revision])
  useEffect(() => {
    setAo(0)
    setFilter('')
  }, [cid])
  async function run(fn: () => Promise<unknown>, refresh = true) {
    if (busy) return
    setBusy(true)
    setMessage('')
    E('')
    try {
      await fn()
      setMessage('Modification enregistrée.')
      try {
        if (refresh) await onChange()
      } catch (e) {
        E('Modification enregistrée, mais actualisation incomplète : ' + err(e))
      } finally {
        setRevision((x) => x + 1)
      }
    } catch (e) {
      E(err(e))
    } finally {
      setBusy(false)
    }
  }
  const action = (name: string, data: Record<string, unknown>) =>
    run(() => rpc('admin_action', { p_action: name, p_data: { ...data, challenge_id: cid } }))
  const status = (value: string) =>
    run(() =>
      rpc(isProgram ? 'admin_program_set_status' : 'admin_set_status', {
        p_challenge: cid,
        p_status: value
      })
    )
  const s = snapshot?.challenge.id === cid && loadedSection === snapshotSection ? snapshot : null
  const c = needsEdition ? (edition?.id === cid ? edition : null) : s?.challenge
  const retryLoad = () => Retry((v) => v + 1)
  const loadNotice = (loading: boolean, error: string) => (
    <div className="admin-actions" role={error ? 'alert' : 'status'}>
      <span>
        {error || (loading ? 'Chargement de l’édition…' : 'Données de l’édition indisponibles.')}
      </span>
      {!loading && (
        <button type="button" className="outline" onClick={retryLoad}>
          Réessayer
        </button>
      )}
    </div>
  )
  const tabs = cid
    ? [
        ...(isProgram
          ? ['Programme', 'Participants']
          : [
              'Vue générale',
              'Participants',
              'Équipes',
              'Activités',
              ...(permissions?.rules ? ['Barèmes'] : []),
              ...(permissions?.rewards ? ['Bonus', 'Succès'] : []),
              ...(permissions?.exports ? ['Exports'] : [])
            ]),
        ...(globalAdmin ? ['Modérateurs'] : []),
        'Journal événement',
        'Paramètres'
      ]
    : []
  const openTab = (name: string) => {
    setTab(name)
    E('')
    setMessage('')
  }

  return (
    <section className="admin-panel">
      <div className="event-admin-toolbar">
        {tabs.length > 0 && (
          <nav className="admin-nav" aria-label="Gestion de l’événement">
            {tabs.map((name) => (
              <button
                type="button"
                key={name}
                className={tab === name ? 'selected' : ''}
                aria-current={tab === name ? 'page' : undefined}
                onClick={() => openTab(name)}
              >
                {name}
              </button>
            ))}
          </nav>
        )}
        {globalAdmin && (
          <div className="event-admin-create">
            <button
              type="button"
              className="event-admin-create-button"
              aria-current={tab === 'Créer un événement' ? 'page' : undefined}
              onClick={() => openTab('Créer un événement')}
            >
              <Glyph name="plus" size={18} />
              Créer un événement
            </button>
          </div>
        )}
      </div>
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
      {message && (
        <p role="status" className="notice">
          {message}
        </p>
      )}
      {tab === 'Paramètres' ? (
        <div className="admin-challenge-layout" style={{ gridTemplateColumns: 'minmax(0,1fr)' }}>
          <section
            className="admin-challenge-card admin-challenge-current"
            aria-labelledby="selected-challenge-title"
          >
            <div className="admin-challenge-card-heading">
              <span className="admin-challenge-icon">
                <Glyph name="settings" size={22} />
              </span>
              <div>
                <h3 id="selected-challenge-title">
                  {isProgram
                    ? 'Modifier le programme sélectionné'
                    : 'Modifier le challenge sélectionné'}
                </h3>
                <p>Paramètres et gestion de l’édition actuellement sélectionnée.</p>
              </div>
            </div>
            {!cid && (
              <p className="sub">Sélectionne une édition dans le menu en haut de la page.</p>
            )}
            {cid && (!c || editionLoading) ? loadNotice(editionLoading, editionError) : null}
            {c && !editionLoading && (
              <>
                <div className="admin-selected-edition">
                  <strong>{c.name}</strong>
                  <span>{formatDateRange(c.starts_on, c.ends_on)}</span>
                  <Status status={c.status} archived={c.archived} />
                </div>
                <ChallengeEditor
                  key={'challenge:' + c.id + ':' + revision}
                  c={c}
                  busy={busy}
                  action={action}
                />
                <EventEmblemEditor key={'emblem:' + c.id} event={c} onSaved={onChange} />
                <EventIdentityEditor key={'identity:' + c.id} event={c} onSaved={onChange} />
                <EventRegulationEditor key={'regulation:' + c.id} event={c} onSaved={onChange} />
                {globalAdmin && !isProgram && (
                  <EventTemplateSave key={'template:' + c.id} event={c} />
                )}
                {c.status === 'draft' && !isProgram && (
                  <EventValidation cid={c.id} revision={revision} />
                )}
                {c.status === 'draft' && isProgram && (
                  <p className="sub">
                    Ajoute au moins une séance (hors repos et annulation) dans Programme avant
                    publication.
                  </p>
                )}
                <EventAccessEditor key={'access:' + c.id} event={c} onSaved={onChange} />
                <div className="admin-actions">
                  {c.status === 'draft' && permissions?.closure && (
                    <button
                      disabled={busy}
                      onClick={() => {
                        if (
                          confirm(
                            isProgram
                              ? 'Publier le programme et verrouiller ses dates? Les séances sans déclaration restent modifiables.'
                              : 'Publier et verrouiller dates, barèmes et paramètres?'
                          )
                        )
                          void status('published')
                      }}
                    >
                      Publier
                    </button>
                  )}
                  {c.status === 'published' && permissions?.closure && (
                    <button
                      disabled={busy}
                      onClick={() => {
                        if (confirm('Clôturer cette édition?')) void status('closed')
                      }}
                    >
                      Clôturer
                    </button>
                  )}
                  {c.status !== 'draft' && permissions?.closure && (
                    <button
                      className="outline"
                      disabled={busy}
                      onClick={() => {
                        if (
                          confirm(
                            c.archived
                              ? 'Désarchiver (reste clôturée)?'
                              : 'Archiver et clôturer cette édition?'
                          )
                        )
                          void action(c.archived ? 'unarchive' : 'archive', {})
                      }}
                    >
                      {c.archived ? 'Désarchiver' : 'Archiver'}
                    </button>
                  )}
                  {globalAdmin && (c.archived || c.status === 'draft') && (
                    <button
                      className="outline danger"
                      disabled={busy}
                      onClick={() => {
                        const name = prompt(
                          'Suppression définitive des activités, équipes et inscriptions de cette édition. Saisis exactement son nom :'
                        )
                        if (name === c.name && confirm('Confirmer la suppression définitive?'))
                          void action('delete_challenge', { confirm_name: name })
                      }}
                    >
                      Supprimer l’édition
                    </button>
                  )}
                </div>
              </>
            )}
          </section>
        </div>
      ) : tab === 'Créer un événement' && globalAdmin ? (
        <div className="admin-challenge-layout" style={{ gridTemplateColumns: 'minmax(0,1fr)' }}>
          <section
            className="admin-challenge-card admin-challenge-new"
            aria-labelledby="new-challenge-title"
          >
            <div className="admin-challenge-card-heading">
              <span className="admin-challenge-icon">
                <Glyph name="plus" size={22} />
              </span>
              <div>
                <h3 id="new-challenge-title">Créer un nouvel événement</h3>
                <p>Crée une édition indépendante, sans modifier l’édition sélectionnée.</p>
              </div>
            </div>
            <div className="program-type-options" role="group" aria-label="Type d’événement">
              <button
                type="button"
                className="outline"
                data-event-kind="challenge"
                aria-pressed={creationType === 'challenge'}
                onClick={() => setCreationType('challenge')}
              >
                <Glyph name="trophy" size={24} />
                <span>
                  <strong>Challenge sportif</strong>
                  <small>Points, équipes et classements</small>
                </span>
              </button>
              <button
                type="button"
                className="outline"
                data-event-kind="program"
                aria-pressed={creationType === 'program'}
                onClick={() => setCreationType('program')}
              >
                <Glyph name="calendar" size={24} />
                <span>
                  <strong>Programme d’entraînement</strong>
                  <small>Calendrier, séances et assiduité</small>
                </span>
              </button>
            </div>
            {creationType === 'program' ? (
              <ProgramCreate onCreated={onDraftCreated} />
            ) : (
              <EventTemplateWizard onCreated={onDraftCreated} />
            )}
            {c && !editionLoading && (
              <details className="admin-challenge-duplicate">
                <summary>Créer à partir de l’édition sélectionnée</summary>
                <DuplicateForm
                  key={'duplicate:' + c.id}
                  c={c}
                  busy={busy}
                  onDuplicate={(name, start, end) =>
                    run(async () => {
                      const id = await rpc<string>(
                        c.event_type === 'program'
                          ? 'admin_duplicate_program'
                          : 'admin_duplicate_event',
                        {
                          p_challenge: c.id,
                          p_name: name,
                          p_start: start,
                          p_end: end
                        }
                      )
                      try {
                        await onDraftCreated(id)
                      } catch (e) {
                        E('Événement dupliqué, mais actualisation incomplète : ' + err(e))
                      }
                    }, false)
                  }
                />
              </details>
            )}
          </section>
        </div>
      ) : !cid ? (
        <p>Sélectionne une édition dans le menu supérieur.</p>
      ) : isProgram && edition && (tab === 'Programme' || tab === 'Participants') ? (
        <ProgramAdmin
          key={cid + '|' + tab}
          event={edition}
          view={tab === 'Programme' ? 'schedule' : 'participants'}
          onChange={onChange}
        />
      ) : ['Vue générale', 'Participants', 'Exports'].includes(tab) ? (
        edition && (tab !== 'Exports' || permissions?.exports) ? (
          <OrganizerTools
            key={cid + '|' + tab}
            event={edition}
            tab={tab}
            revision={revision}
            busy={busy}
            action={action}
            onRefresh={async () => {
              setRevision((v) => v + 1)
              await onChange()
            }}
            onActivities={(id) => {
              setAo(0)
              setFilter(id)
              setTab('Activités')
            }}
          />
        ) : (
          <p>Accès indisponible.</p>
        )
      ) : tab === 'Modérateurs' && globalAdmin ? (
        <ModeratorPanel
          key={cid}
          cid={cid}
          revision={revision}
          onChange={async () => {
            setRevision((v) => v + 1)
            await onChange()
          }}
        />
      ) : tab === 'Journal événement' ? (
        <EventAudit key={cid} cid={cid} revision={revision} />
      ) : tab === 'Succès' ? (
        permissions?.rewards && c && !editionLoading ? (
          <SuccessAdmin key={c.id} edition={c} onChange={onChange} />
        ) : (
          loadNotice(editionLoading, editionError)
        )
      ) : tab === 'Bonus' ? (
        permissions?.rewards && c && !editionLoading ? (
          <BonusManagement
            key={c.id}
            edition={c}
            onChange={onChange}
            busy={busy}
            saveGroup={(points, min, limit) =>
              run(() =>
                rpc('admin_configure_group_bonus', {
                  p_challenge: c.id,
                  p_points: points,
                  p_min_members: min,
                  p_weekly_limit: limit
                })
              )
            }
            featureGroup={(value) =>
              run(() =>
                rpc('admin_set_bonus_featured', {
                  p_challenge: c.id,
                  p_kind: 'group',
                  p_id: c.id,
                  p_featured: value
                })
              )
            }
          />
        ) : (
          loadNotice(editionLoading, editionError)
        )
      ) : !s || !c || snapshotLoading ? (
        loadNotice(snapshotLoading, snapshotError)
      ) : (
        <>
          {c.archived && <p className="notice">Édition archivée : lecture seule.</p>}
          {tab === 'Équipes' && (
            <>
              <h3>Équipes et membres</h3>
              <p>
                Limite : {c.max_team_size ?? 'illimitée'} · les transferts recalculent les scores
                collectifs de l’édition.
              </p>
              {s.teams.map((t) => (
                <div className="admin-block" key={t.id}>
                  <h3>
                    {t.name} ({s.members.filter((m) => m.team_id === t.id).length})
                  </h3>
                  <small>Code : {t.invite_code}</small>
                  <div className="admin-actions">
                    <button
                      disabled={busy || c.archived}
                      className="outline"
                      onClick={() => {
                        const name = prompt('Nouveau nom', t.name)
                        if (name?.trim()) void action('rename_team', { team_id: t.id, name })
                      }}
                    >
                      Renommer
                    </button>
                    <button
                      disabled={busy || c.archived || s.members.some((m) => m.team_id === t.id)}
                      className="outline danger"
                      onClick={() => {
                        if (confirm('Supprimer cette équipe vide?'))
                          void action('delete_team', { team_id: t.id })
                      }}
                    >
                      Supprimer
                    </button>
                  </div>
                  <ul>
                    {s.members
                      .filter((m) => m.team_id === t.id)
                      .map((m) => (
                        <li key={m.user_id}>
                          {m.display_name} - {fmt(m.points)} pts
                        </li>
                      ))}
                  </ul>
                </div>
              ))}
              <h3>Transférer un participant</h3>
              <div className="scroll">
                <table>
                  <thead>
                    <tr>
                      <th>Participant</th>
                      <th>Équipe</th>
                      <th>Transfert</th>
                    </tr>
                  </thead>
                  <tbody>
                    {s.members.map((m) => (
                      <tr key={m.user_id}>
                        <td>
                          {m.display_name}
                          {m.suspended ? ' (suspendu)' : ''}
                        </td>
                        <td>{s.teams.find((t) => t.id === m.team_id)?.name ?? 'Sans équipe'}</td>
                        <td>
                          <select
                            aria-label={'Équipe de ' + m.display_name}
                            disabled={busy || c.status !== 'published' || c.archived}
                            value={m.team_id ?? ''}
                            onChange={(e) => {
                              const team_id = e.target.value || null
                              if (
                                confirm('Transférer ce membre? Son score collectif sera réaffecté.')
                              )
                                void action('transfer_member', { user_id: m.user_id, team_id })
                            }}
                          >
                            <option value="">Sans équipe</option>
                            {s.teams.map((t) => (
                              <option key={t.id} value={t.id}>
                                {t.name}
                              </option>
                            ))}
                          </select>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </>
          )}
          {tab === 'Activités' && (
            <>
              <h3>Activités ({acts.total})</h3>
              <label>
                Participant
                <select
                  value={filter}
                  onChange={(e) => {
                    setFilter(e.target.value)
                    setAo(0)
                  }}
                >
                  <option value="">Tous</option>
                  {s.members.map((m) => (
                    <option key={m.user_id} value={m.user_id}>
                      {m.display_name}
                    </option>
                  ))}
                </select>
              </label>
              <div className="scroll">
                <table>
                  <thead>
                    <tr>
                      <th>Participant</th>
                      <th>Date</th>
                      <th>Sport</th>
                      <th>Quantité</th>
                      <th>Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    {acts.rows.map((a) => (
                      <ActivityEditor
                        key={a.id + ':' + revision}
                        a={a}
                        rules={s.rules}
                        c={c}
                        busy={busy}
                        action={action}
                      />
                    ))}
                  </tbody>
                </table>
              </div>
              <Pager offset={ao} total={acts.total} change={setAo} />
            </>
          )}
          {tab === 'Barèmes' && permissions?.rules && (
            <>
              <h3>Catégories et dégressivité</h3>
              <p>
                Les barèmes sont modifiables uniquement en brouillon. Le quota hebdomadaire est la
                quantité jusqu’à laquelle les points sont attribués au barème standard. Après le
                quota, un taux de 0,5 attribue 50 % des points habituels. Le plafond de points est
                une limite distincte.
              </p>
              {orderSports(s.rules).map((r) => (
                <RuleEditor
                  key={r.id + ':' + revision}
                  r={r}
                  locked={c.status !== 'draft' || c.archived === true}
                  busy={busy}
                  action={action}
                />
              ))}
              {c.status === 'draft' && !c.archived && (
                <>
                  <h3>Ajouter une catégorie</h3>
                  <RuleEditor key={'new:' + revision} locked={false} busy={busy} action={action} />
                </>
              )}
            </>
          )}
        </>
      )}
    </section>
  )
}
type Action = (name: string, data: Record<string, unknown>) => Promise<void>
function ChallengeEditor({ c, busy, action }: { c: Challenge; busy: boolean; action: Action }) {
  const [name, setName] = useState(c.name)
  const [description, setDescription] = useState(c.description ?? '')
  const [start, setStart] = useState(c.starts_on)
  const [end, setEnd] = useState(c.ends_on)
  const [limit, L] = useState(c.max_team_size == null ? '' : String(c.max_team_size))
  const [scoring, setScoring] = useState(c.team_scoring ?? 'sum')
  const lock = c.status !== 'draft',
    disabled = busy || c.archived === true
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault()
        void action('edit_challenge', {
          name,
          description,
          starts_on: start,
          ends_on: end,
          max_team_size: limit === '' ? null : Number(limit),
          team_scoring: scoring
        })
      }}
    >
      <h3>Paramètres de l’édition</h3>
      <label>
        Nom
        <input
          required
          maxLength={100}
          value={name}
          disabled={disabled}
          onChange={(e) => setName(e.target.value)}
        />
      </label>
      <label>
        Description
        <textarea
          rows={4}
          maxLength={3000}
          value={description}
          disabled={disabled}
          onChange={(e) => setDescription(e.target.value)}
        />
      </label>
      <div className="fields">
        <label>
          Début
          <input
            type="date"
            required
            value={start}
            disabled={disabled || lock}
            onChange={(e) => setStart(e.target.value)}
          />
        </label>
        <label>
          Fin
          <input
            type="date"
            required
            min={start}
            value={end}
            disabled={disabled || lock}
            onChange={(e) => setEnd(e.target.value)}
          />
        </label>
        {c.event_type !== 'program' && (
          <label>
            Taille maximale (vide = illimitée)
            <input
              type="number"
              min={1}
              max={10000}
              step={1}
              value={limit}
              disabled={disabled || lock}
              onChange={(e) => L(e.target.value)}
            />
          </label>
        )}
      </div>
      {c.event_type !== 'program' && (
        <label>
          Classement par équipe
          <select
            value={scoring}
            disabled={disabled || lock}
            onChange={(e) => setScoring(e.target.value)}
          >
            <option value="sum">Somme</option>
            <option value="average">Moyenne (tous les membres, y compris à zéro)</option>
          </select>
        </label>
      )}
      <button disabled={disabled}>Enregistrer</button>
      {lock && (
        <p>
          {c.event_type === 'program'
            ? 'Dates verrouillées après publication.'
            : 'Dates et paramètres de score verrouillés après publication.'}
        </p>
      )}
    </form>
  )
}
function DuplicateForm({
  c,
  busy,
  onDuplicate
}: {
  c: Challenge
  busy: boolean
  onDuplicate: (name: string, start: string, end: string) => Promise<void>
}) {
  const [name, N] = useState(c.name + ' - copie')
  const [start, S] = useState(c.starts_on)
  const [end, E] = useState(c.ends_on)
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault()
        void onDuplicate(name, start, end)
      }}
    >
      <h3>Dupliquer un événement</h3>
      <p>
        {c.event_type === 'program'
          ? 'Les paramètres et séances sont copiés dans un nouveau brouillon et les dates sont décalées. Les inscriptions et déclarations ne sont pas copiées.'
          : 'Les paramètres, barèmes, bonus et succès sont copiés dans un nouveau brouillon. Les dates sont décalées et les codes d’invitation sont renouvelés. Les comptes, équipes, inscriptions et activités ne sont pas copiés.'}
      </p>
      <div className="fields">
        <label>
          Nom
          <input required maxLength={100} value={name} onChange={(e) => N(e.target.value)} />
        </label>
        <label>
          Début
          <input required type="date" value={start} onChange={(e) => S(e.target.value)} />
        </label>
        <label>
          Fin
          <input required type="date" min={start} value={end} onChange={(e) => E(e.target.value)} />
        </label>
      </div>
      <button disabled={busy}>Dupliquer</button>
    </form>
  )
}
function RuleEditor({
  r,
  locked,
  busy,
  action
}: {
  r?: Rule
  locked: boolean
  busy: boolean
  action: Action
}) {
  const [label, setLabel] = useState(r?.label ?? '')
  const [unit, setUnit] = useState(r?.unit ?? 'km')
  const [rate, setRate] = useState(String(r?.units_per_point ?? 1))
  const [cap, setCap] = useState(r?.full_rate_limit == null ? '' : String(r.full_rate_limit))
  const [excess, setExcess] = useState(String(r?.excess_rate ?? 0))
  const [limit2, setLimit2] = useState(
    r?.second_rate_limit == null ? '' : String(r.second_rate_limit)
  )
  const [lastRate, setLastRate] = useState(String(r?.final_rate ?? 0))
  const [pointCap, setPointCap] = useState(
    r?.weekly_points_cap == null ? '' : String(r.weekly_points_cap)
  )
  const [round, setRound] = useState<NonNullable<Rule['rounding']>>(r?.rounding ?? 'none')
  const [sim, setSim] = useState('60')
  const settings = {
    units_per_point: Number(rate),
    full_rate_limit: cap === '' ? null : Number(cap),
    excess_rate: Number(excess),
    second_rate_limit: limit2 === '' ? null : Number(limit2),
    final_rate: Number(lastRate),
    weekly_points_cap: pointCap === '' ? null : Number(pointCap),
    rounding: round
  }
  let valid = false,
    simulated: number | null = null
  try {
    rulePoints(0, settings)
    valid = rate !== '' && excess !== '' && lastRate !== ''
    if (valid && sim !== '') simulated = rulePoints(Number(sim), settings)
  } catch {}
  function save(e: FormEvent) {
    e.preventDefault()
    if (!valid) return
    void action('save_rule', { rule_id: r?.id ?? null, label, unit, ...settings })
  }
  return (
    <form className="admin-block" onSubmit={save}>
      <div className="admin-rule-fields">
        <label>
          <span className="sport-name">
            <SportIcon label={label} /> Activité
          </span>
          <input
            required
            maxLength={100}
            disabled={locked || busy}
            value={label}
            onChange={(e) => setLabel(e.target.value)}
          />
        </label>
        <label>
          Unité
          <input
            required
            maxLength={20}
            disabled={locked || busy}
            value={unit}
            onChange={(e) => setUnit(e.target.value)}
          />
        </label>
        <label>
          Unités / pt
          <input
            required
            type="number"
            min="0.0001"
            step="any"
            disabled={locked || busy}
            value={rate}
            onChange={(e) => setRate(e.target.value)}
          />
        </label>
        <label>
          Quota hebdomadaire (vide = aucun)
          <input
            type="number"
            min={0}
            step="any"
            disabled={locked || busy}
            value={cap}
            onChange={(e) => setCap(e.target.value)}
          />
        </label>
        <label>
          Taux excédent (0-1)
          <input
            required
            type="number"
            min={0}
            max={1}
            step="any"
            disabled={locked || busy}
            value={excess}
            onChange={(e) => setExcess(e.target.value)}
          />
        </label>
      </div>
      <details>
        <summary>Règles avancées et simulateur</summary>
        <div className="admin-rule-fields">
          <label>
            Fin du 2e palier (facultatif)
            <input
              type="number"
              min="0"
              step="any"
              value={limit2}
              disabled={locked || busy}
              onChange={(e) => setLimit2(e.target.value)}
            />
          </label>
          <label>
            Taux du 3e palier
            <input
              type="number"
              min="0"
              max="1"
              step="any"
              required
              value={lastRate}
              disabled={locked || busy}
              onChange={(e) => setLastRate(e.target.value)}
            />
          </label>
          <label>
            Maximum de points / semaine
            <input
              type="number"
              min="0"
              step="any"
              value={pointCap}
              disabled={locked || busy}
              onChange={(e) => setPointCap(e.target.value)}
            />
          </label>
          <label>
            Arrondi
            <select
              value={round}
              disabled={locked || busy}
              onChange={(e) => setRound(e.target.value as NonNullable<Rule['rounding']>)}
            >
              <option value="none">Aucun</option>
              <option value="floor">Entier inférieur</option>
              <option value="nearest">Entier le plus proche</option>
            </select>
          </label>
          <label>
            Simuler la quantité hebdo.
            <input
              type="number"
              min="0"
              step="any"
              value={sim}
              onChange={(e) => setSim(e.target.value)}
            />
          </label>
        </div>
        <p>
          {simulated === null
            ? valid
              ? 'Saisis une quantité à simuler.'
              : 'Vérifier les valeurs : le deuxième seuil doit dépasser le premier.'
            : 'Résultat simulé : ' + fmt(simulated) + ' pts'}
        </p>
        <small>Arrondi après cumul hebdomadaire de cette catégorie, puis plafond de points.</small>
      </details>
      {!locked && (
        <>
          <button disabled={busy || !valid}>{r ? 'Enregistrer' : 'Ajouter'}</button>
          {r && (
            <button
              type="button"
              disabled={busy}
              className="outline danger"
              onClick={() => {
                if (confirm('Supprimer ce barème inutilisé?'))
                  void action('delete_rule', { rule_id: r.id })
              }}
            >
              Supprimer
            </button>
          )}
        </>
      )}
    </form>
  )
}
function ActivityEditor({
  a,
  rules,
  c,
  busy,
  action
}: {
  a: Activity
  rules: Rule[]
  c: Challenge
  busy: boolean
  action: Action
}) {
  const [date, setDate] = useState(a.activity_date)
  const [rid, setRid] = useState(a.rule_id)
  const [quantity, setQuantity] = useState(String(a.quantity))
  const [editing, setEditing] = useState(false)
  const disabled = busy || c.archived === true
  return (
    <tr>
      <td>{a.display_name}</td>
      <td>
        {editing ? (
          <input
            aria-label="Date"
            type="date"
            min={c.starts_on}
            max={c.ends_on}
            value={date}
            onChange={(e) => setDate(e.target.value)}
          />
        ) : (
          a.activity_date
        )}
      </td>
      <td>
        {editing ? (
          <select aria-label="Activité" value={rid} onChange={(e) => setRid(e.target.value)}>
            {orderSports(rules).map((r) => (
              <option key={r.id} value={r.id}>
                {r.label} ({r.unit})
              </option>
            ))}
          </select>
        ) : (
          a.label
        )}
      </td>
      <td>
        {editing ? (
          <input
            aria-label="Quantité"
            type="number"
            step="any"
            min="0.0001"
            max={1000000}
            value={quantity}
            onChange={(e) => setQuantity(e.target.value)}
          />
        ) : (
          fmt(a.quantity) + ' ' + a.unit
        )}
      </td>
      <td>
        {editing ? (
          <>
            <button
              disabled={disabled || !date || !(Number(quantity) > 0 && Number(quantity) <= 1000000)}
              onClick={() => {
                if (confirm('Corriger cette déclaration?'))
                  void action('correct_activity', {
                    activity_id: a.id,
                    activity_date: date,
                    rule_id: rid,
                    quantity: Number(quantity)
                  })
              }}
            >
              Enregistrer
            </button>
            <button onClick={() => setEditing(false)}>Annuler</button>
          </>
        ) : (
          <>
            <button disabled={disabled} className="outline" onClick={() => setEditing(true)}>
              Corriger
            </button>
            <button
              disabled={disabled}
              className="outline danger"
              onClick={() => {
                if (confirm('Supprimer définitivement cette activité?'))
                  void action('delete_activity', { activity_id: a.id })
              }}
            >
              Supprimer
            </button>
          </>
        )}
      </td>
    </tr>
  )
}
function RankTable({ rows }: { rows: Rank[] }) {
  return (
    <div className="scroll">
      <table>
        <thead>
          <tr>
            <th>Nom</th>
            <th>Semaine</th>
            <th>Total</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={i}>
              <td>{r.name}</td>
              <td>{fmt(r.weekly_points)}</td>
              <td>{fmt(r.points)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}

function GroupBonusEditor({
  c,
  busy,
  save
}: {
  c: Challenge
  busy: boolean
  save: (points: number, min: number, limit: number) => Promise<void>
}) {
  const [points, setPoints] = useState(String(c.group_bonus_points ?? 0))
  const [minimum, setMinimum] = useState(String(c.group_bonus_min_members ?? 3))
  const [limit, setLimit] = useState(String(c.group_bonus_weekly_limit ?? 1))
  const locked = c.archived || c.status === 'closed'

  return (
    <form
      className="admin-block"
      onSubmit={(event) => {
        event.preventDefault()
        if (
          confirm(
            'Enregistrer les paramètres? Les changements peuvent recalculer les bonus des semaines passées. Les points et le minimum restent verrouillés dès qu’une activité est admissible au bonus actuel.'
          )
        ) {
          void save(Number(points), Number(minimum), Number(limit))
        }
      }}
    >
      <h3>Bonus d’activité de groupe</h3>
      <p>
        Un bonus par jour admissible, jusqu’à la limite hebdomadaire. 0 point désactive le bonus. La
        fréquence reste modifiable pendant l’édition; les points et le minimum sont verrouillés dès
        qu’une activité est admissible au bonus actuel. Les déclarations sans bonus ne bloquent pas
        la configuration.
      </p>
      <div className="fields">
        <label>
          Points par bonus
          <input
            type="number"
            required
            min="0"
            max="1000"
            step="0.5"
            disabled={locked || busy}
            value={points}
            onChange={(event) => setPoints(event.target.value)}
          />
        </label>
        <label>
          Autres coéquipiers minimum
          <input
            type="number"
            required
            min="1"
            max="50"
            step="1"
            disabled={locked || busy}
            value={minimum}
            onChange={(event) => setMinimum(event.target.value)}
          />
        </label>
        <label>
          Nombre maximal par semaine
          <input
            type="number"
            required
            min="1"
            max="7"
            step="1"
            disabled={locked || busy}
            value={limit}
            onChange={(event) => setLimit(event.target.value)}
          />
        </label>
      </div>
      <p>
        Maximum hebdomadaire : <strong>{fmt(Number(points) * Number(limit))} pts</strong>
      </p>
      <button disabled={busy || locked}>Enregistrer le bonus</button>
    </form>
  )
}

type BonusManagementProps = {
  edition: Challenge
  onChange: () => Promise<void>
  busy: boolean
  saveGroup: (points: number, minimum: number, limit: number) => Promise<void>
  featureGroup: (value: boolean) => Promise<void>
}

// The bonus screen needs rules, not the expensive admin score snapshot.
function BonusManagement({
  edition,
  onChange,
  busy,
  saveGroup,
  featureGroup
}: BonusManagementProps) {
  const [sports, setSports] = useState<Rule[] | null>(null)
  const [error, setError] = useState('')
  const [retry, setRetry] = useState(0)
  const locked = edition.archived || edition.status === 'closed'

  useEffect(() => {
    let active = true
    const controller = new AbortController()
    const timer = window.setTimeout(() => {
      if (active) {
        active = false
        controller.abort()
        setError('Le chargement des sports a pris trop de temps. Réessaie.')
      }
    }, 15000)
    setSports(null)
    setError('')
    async function loadRules() {
      try {
        if (!db) throw Error('Supabase non configuré')
        const { data, error } = await db
          .from('rules')
          .select('*')
          .eq('challenge_id', edition.id)
          .order('sort_order')
          .abortSignal(controller.signal)
        if (error) throw error
        if (active) setSports(data as Rule[])
      } catch (e) {
        if (active) setError(err(e))
      } finally {
        window.clearTimeout(timer)
      }
    }
    void loadRules()
    return () => {
      active = false
      window.clearTimeout(timer)
      controller.abort()
    }
  }, [edition.id, retry])

  return (
    <div className="bonus-management">
      <p>
        Gère tous les bonus de cette édition. Les bonus mis en avant apparaissent dans l’encart
        Événements de l’accueil lorsqu’ils sont actifs ou à venir.
      </p>
      <section className="bonus-admin-category">
        <BonusAdmin edition={edition} onChange={onChange} />
      </section>
      <section className="bonus-admin-category">
        {sports ? (
          <AutomaticBonusAdmin
            key={edition.id}
            edition={edition}
            sports={sports}
            onChange={onChange}
          />
        ) : error ? (
          <p className="admin-error" role="alert">
            {error}{' '}
            <button type="button" className="link" onClick={() => setRetry((v) => v + 1)}>
              Réessayer
            </button>
          </p>
        ) : (
          <p role="status">Chargement des sports…</p>
        )}
      </section>
      {sports && (
        <section className="bonus-admin-category">
          <CollectiveBonusAdmin
            key={edition.id}
            edition={edition}
            sports={sports}
            onChange={onChange}
          />
        </section>
      )}
      <section className="bonus-admin-category">
        <h3>Bonus de groupe</h3>
        <article className="admin-block">
          <h3>Bonus de groupe · +{fmt(Number(edition.group_bonus_points ?? 0))} pts / bonus</h3>
          <p>
            {Number(edition.group_bonus_points ?? 0) > 0 ? 'Activé' : 'Désactivé'} ·{' '}
            {edition.group_bonus_min_members ?? 3} autres coéquipiers minimum ·{' '}
            {edition.group_bonus_weekly_limit ?? 1} fois / semaine
          </p>
          <FeatureToggle
            checked={!!edition.group_bonus_featured}
            disabled={busy || !!locked}
            onChange={(value) => void featureGroup(value)}
          />
        </article>
        <details className="bonus-create">
          <summary>Configurer le bonus de groupe</summary>
          <GroupBonusEditor c={edition} busy={busy} save={saveGroup} />
        </details>
      </section>
    </div>
  )
}
