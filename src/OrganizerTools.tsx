// Outils des gestionnaires d’édition : statistiques, participants, export et modération.
import { useEffect, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
import { csvText } from './admin-utils.mjs'
import { recapWeeks } from './recap-utils.mjs'
import { Glyph, Progress } from './ui'
export type Permissions = {
  manage: boolean
  rewards: boolean
  rules: boolean
  exports: boolean
  closure: boolean
}
type Event = {
  id: string
  name: string
  starts_on: string
  ends_on: string
  status: string
  archived?: boolean
}
type Member = {
  id: string
  name: string
  team_id: string | null
  team: string | null
  suspended: boolean
  points: number
  activities: number
  active_days: number
  last_activity: string | null
}
type Ranking = {
  id: string
  name: string
  points: number
  weekly_points: number
  total_rank: number
  weekly_rank: number
}
type Overview = {
  name: string
  participants: number
  teams: number
  team_options: { id: string; name: string }[]
  active: number
  without_team: number
  activities: number
  points: number
  bonus_points: number
  collective_points: number
  bonus_count: number
  success_count: number
  members: Member[]
  sports: { label: string; unit: string; quantity: number; activities: number; points: number }[]
  weeks: { week: string; active: number; activities: number; points: number }[]
  successes: { label: string; kind: string; count: number }[]
  rankings: { individual: Ranking[]; teams: Ranking[] } | null
}
type Moderator = { id: string; name: string; suspended: boolean } & Omit<Permissions, 'manage'>
type Moderators = { assigned: Moderator[]; candidates: { id: string; name: string }[] }
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
const today = () =>
  new Intl.DateTimeFormat('sv-SE', {
    timeZone: 'America/Toronto',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  }).format(new Date())
async function call<T>(
  name: string,
  args: Record<string, unknown>,
  signal?: AbortSignal
): Promise<T> {
  if (!db) throw Error('Supabase non configuré')
  const q = db.rpc(name, args),
    { data, error } = signal ? await readWithTimeout(q, 20000, signal) : await q
  if (error) throw error
  return data as T
}
export function useOrganizerPermissions(cid: string, globalAdmin: boolean, revision: number) {
  const [result, setResult] = useState<{ key: string; value: Permissions } | null>(null)
  const key = cid + '|' + revision
  useEffect(() => {
    if (!cid || globalAdmin) return
    const c = new AbortController()
    void call<Permissions>('my_organizer_permissions', { p_challenge: cid }, c.signal)
      .then((value) => {
        if (!c.signal.aborted) setResult({ key, value })
      })
      .catch(() => {})
    return () => c.abort()
  }, [cid, key, globalAdmin])
  return globalAdmin
    ? { manage: true, rewards: true, rules: true, exports: true, closure: true }
    : result?.key === key
      ? result.value
      : null
}
function download(name: string, rows: (string | number | null)[][]) {
  const url = URL.createObjectURL(
      new Blob(['\ufeff', csvText(rows)], { type: 'text/csv;charset=utf-8' })
    ),
    a = document.createElement('a')
  a.href = url
  a.download = name
  document.body.appendChild(a)
  a.click()
  a.remove()
  window.setTimeout(() => URL.revokeObjectURL(url), 1000)
}
function useRead<T>(name: string, args: Record<string, unknown>, key: string) {
  const [result, S] = useState<{ key: string; data: T | null; error: string } | null>(null)
  const [retry, setRetry] = useState(0)
  const requestKey = key + '|' + retry
  useEffect(() => {
    const c = new AbortController()
    void call<T>(name, args, c.signal)
      .then((data) => {
        if (!c.signal.aborted) S({ key: requestKey, data, error: '' })
      })
      .catch((e) => {
        if (!c.signal.aborted) S({ key: requestKey, data: null, error: err(e) })
      })
    return () => c.abort()
  }, [name, requestKey])
  const current = result?.key === requestKey ? result : null
  return {
    data: current?.data ?? null,
    error: current?.error ?? '',
    loading: !current,
    retry: () => setRetry((v) => v + 1)
  }
}
function ReadStatus({ error, retry }: { error: string; retry: () => void }) {
  return (
    <p role={error ? 'alert' : 'status'}>
      {error || 'Chargement…'}{' '}
      {error && (
        <button className="link" type="button" onClick={retry}>
          Réessayer
        </button>
      )}
    </p>
  )
}
function WeekPicker({
  event,
  value,
  onChange
}: {
  event: Event
  value: string
  onChange: (v: string) => void
}) {
  return (
    <label>
      Période
      <select value={value} onChange={(e) => onChange(e.target.value)}>
        <option value="">Tout l’événement</option>
        {recapWeeks(event.starts_on, event.ends_on, today()).map((w) => (
          <option key={w.week} value={w.week}>
            Semaine {w.number} · {w.week}
          </option>
        ))}
      </select>
    </label>
  )
}
function Dashboard({ d }: { d: Overview }) {
  const max = Math.max(1, ...d.weeks.map((w) => w.active))
  return (
    <>
      <div className="admin-stats">
        {[
          ['Participants', d.participants],
          ['Participants actifs', d.active],
          ['Sans équipe', d.without_team],
          ['Équipes', d.teams],
          ['Activités', d.activities],
          ['Points individuels', d.points],
          ['Points bonus individuels', d.bonus_points],
          ['Points bonus collectifs', d.collective_points],
          ['Bonus obtenus', d.bonus_count],
          ['Succès obtenus', d.success_count]
        ].map(([l, v]) => (
          <div key={l}>
            <small>{l}</small>
            <strong>{fmt(Number(v))}</strong>
          </div>
        ))}
      </div>
      <p className="sub">
        {d.participants ? fmt((100 * d.active) / d.participants) : '0'} % des inscrits ont déclaré
        au moins une activité sur la période.
      </p>
      <div className="organizer-grid">
        <div className="admin-block">
          <h3>Participation par semaine</h3>
          {d.weeks.length ? (
            d.weeks.map((w) => (
              <div key={w.week} className="organizer-bar">
                <div>
                  <span>{w.week}</span>
                  <strong>
                    {w.active} actifs · {w.activities} activités
                  </strong>
                </div>
                <Progress value={w.active} limit={max} label={'Participants actifs ' + w.week} />
              </div>
            ))
          ) : (
            <p>Aucune activité.</p>
          )}
        </div>
        <div className="admin-block">
          <h3>Points par sport</h3>
          {d.sports.map((s) => (
            <div className="organizer-bar" key={s.label + '|' + s.unit}>
              <div>
                <span>
                  {s.label} · {fmt(s.quantity)} {s.unit}
                </span>
                <strong>{fmt(s.points)} pts</strong>
              </div>
              <Progress
                value={s.points}
                limit={Math.max(1, ...d.sports.map((x) => Number(x.points)))}
                label={s.label}
              />
            </div>
          ))}
        </div>
        <div className="admin-block">
          <h3>Succès les plus obtenus</h3>
          {d.successes.length ? (
            d.successes.map((s) => (
              <div className="section-heading" key={s.kind + '|' + s.label}>
                <span>{s.label}</span>
                <strong>{s.count}</strong>
              </div>
            ))
          ) : (
            <p>Aucun succès.</p>
          )}
        </div>
      </div>
    </>
  )
}
function ParticipantList({
  event,
  d,
  busy,
  action,
  onRefresh,
  onActivities
}: {
  event: Event
  d: Overview
  busy: boolean
  action: (name: string, data: Record<string, unknown>) => Promise<void>
  onRefresh: () => Promise<void>
  onActivities: (id: string) => void
}) {
  const [q, setQ] = useState('')
  const [filter, setFilter] = useState('all')
  const [page, setPage] = useState(0)
  const [sort, setSort] = useState('name')
  const [pending, setPending] = useState(false)
  const [error, setError] = useState('')
  const teams = d.team_options.map((t) => [t.id, t.name] as const)
  const rows = d.members
    .filter(
      (m) =>
        m.name.toLocaleLowerCase('fr-CA').includes(q.trim().toLocaleLowerCase('fr-CA')) &&
        (filter === 'all' ||
          (filter === 'solo' && !m.team_id) ||
          (filter === 'inactive' && !m.activities) ||
          (filter === 'suspended' && m.suspended) ||
          m.team_id === filter)
    )
    .sort((a, b) =>
      sort === 'points'
        ? b.points - a.points || a.name.localeCompare(b.name)
        : sort === 'activities'
          ? b.activities - a.activities || a.name.localeCompare(b.name)
          : a.name.localeCompare(b.name, 'fr-CA')
    )
  const index = Math.min(page, Math.max(0, Math.ceil(rows.length / 25) - 1))
  async function change(m: Member, kind: 'rename' | 'remove') {
    const name = prompt(
      kind === 'rename'
        ? 'Nom affiché dans cet événement'
        : 'Cette action retire l’inscription, les activités et les bonus de ce participant, sans supprimer son compte. Les scores collectifs seront recalculés. Saisis son nom exact pour confirmer.',
      kind === 'rename' ? m.name : ''
    )
    if (name === null || (kind === 'remove' && name !== m.name)) return
    setPending(true)
    setError('')
    try {
      await call('admin_manage_participant', {
        p_challenge: event.id,
        p_user: m.id,
        p_action: kind,
        p_name: name
      })
      await onRefresh()
    } catch (e) {
      setError(err(e))
    } finally {
      setPending(false)
    }
  }
  const locked = event.archived || event.status === 'closed' || busy || pending
  return (
    <>
      <h3>
        Participants ({rows.length} / {d.participants})
      </h3>
      <div className="fields">
        <label>
          Rechercher
          <input
            value={q}
            onChange={(e) => {
              setQ(e.target.value)
              setPage(0)
            }}
          />
        </label>
        <label>
          Filtrer
          <select
            value={filter}
            onChange={(e) => {
              setFilter(e.target.value)
              setPage(0)
            }}
          >
            <option value="all">Tous</option>
            <option value="solo">Sans équipe</option>
            <option value="inactive">Aucune activité sur la période</option>
            <option value="suspended">Comptes suspendus</option>
            {teams.map(([id, n]) => (
              <option key={id} value={id}>
                {n}
              </option>
            ))}
          </select>
        </label>
        <label>
          Trier
          <select
            value={sort}
            onChange={(e) => {
              setSort(e.target.value)
              setPage(0)
            }}
          >
            <option value="name">Nom</option>
            <option value="points">Points</option>
            <option value="activities">Activités</option>
          </select>
        </label>
      </div>
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
      <div className="scroll">
        <table>
          <thead>
            <tr>
              <th>Participant</th>
              <th>Équipe</th>
              <th>Points</th>
              <th>Activités</th>
              <th>Dernière activité</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {rows.slice(index * 25, index * 25 + 25).map((m) => (
              <tr key={m.id}>
                <td>
                  {m.name}
                  {m.suspended && <small> · Suspendu</small>}
                </td>
                <td>{m.team ?? 'Sans équipe'}</td>
                <td>{fmt(m.points)}</td>
                <td>{m.activities}</td>
                <td>{m.last_activity ?? '–'}</td>
                <td>
                  <button type="button" className="outline" onClick={() => onActivities(m.id)}>
                    Activités
                  </button>
                  <button
                    type="button"
                    className="outline"
                    disabled={locked}
                    onClick={() => void change(m, 'rename')}
                  >
                    Renommer
                  </button>
                  <select
                    aria-label={'Équipe de ' + m.name}
                    value={m.team_id ?? ''}
                    disabled={locked || event.status !== 'published'}
                    onChange={(e) => {
                      const id = e.target.value
                      if (confirm('Transférer ce participant? Son score collectif sera réaffecté.'))
                        void action('transfer_member', { user_id: m.id, team_id: id || null })
                    }}
                  >
                    <option value="">Sans équipe</option>
                    {teams.map(([id, name]) => (
                      <option key={id} value={id}>
                        {name}
                      </option>
                    ))}
                  </select>
                  <button
                    type="button"
                    className="outline danger"
                    disabled={locked}
                    onClick={() => void change(m, 'remove')}
                  >
                    Retirer
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="admin-actions">
        <button disabled={index === 0} onClick={() => setPage(index - 1)}>
          Précédent
        </button>
        <small>
          {rows.length ? index * 25 + 1 : 0}–{Math.min(rows.length, (index + 1) * 25)} /{' '}
          {rows.length}
        </small>
        <button disabled={(index + 1) * 25 >= rows.length} onClick={() => setPage(index + 1)}>
          Suivant
        </button>
      </div>
    </>
  )
}
type Cell = string | number | null
type ExportRow = Record<string, Cell>
function ExportCenter({ event, d, week }: { event: Event; d: Overview; week: string }) {
  const [team, setTeam] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, E] = useState('')
  const teams = d.team_options.map((t) => [t.id, t.name] as const)
  const members = d.members.filter((m) => !team || m.team_id === team)
  const suffix = '-' + event.id.slice(0, 8) + (week ? '-' + week : '') + '.csv'
  async function exportRows(kind: string) {
    setBusy(true)
    E('')
    try {
      const keys =
        kind === 'activities'
          ? ['participant', 'team', 'activity_date', 'label', 'quantity', 'unit', 'points']
          : ['participant', 'team', 'activity_date', 'label', 'kind', 'points']
      const headers =
        kind === 'activities'
          ? ['Participant', 'Équipe', 'Date', 'Sport', 'Quantité', 'Unité', 'Points']
          : ['Participant', 'Équipe', 'Date', 'Nom', 'Type', 'Points']
      const all: Cell[][] = [headers]
      let offset = 0
      while (true) {
        const { rows } = await call<{ rows: ExportRow[] }>('admin_organizer_export', {
          p_challenge: event.id,
          p_kind: kind,
          p_week: week || null,
          p_team: team || null,
          p_offset: offset
        })
        all.push(...rows.map((r) => keys.map((k) => r[k] ?? null)))
        offset += rows.length
        if (rows.length < 500) break
      }
      download(kind + suffix, all)
    } catch (e) {
      E(err(e))
    } finally {
      setBusy(false)
    }
  }
  const buttons = [
    [
      'Participants',
      () =>
        download('participants' + suffix, [
          ['Nom', 'Équipe', 'Points', 'Activités', 'Jours actifs', 'Dernière activité', 'Suspendu'],
          ...members.map((m) => [
            m.name,
            m.team,
            m.points,
            m.activities,
            m.active_days,
            m.last_activity,
            m.suspended ? 'Oui' : 'Non'
          ])
        ])
    ],
    [
      'Classement individuel',
      () =>
        download('classement-individuel' + suffix, [
          ['Rang', 'Nom', 'Points'],
          ...(d.rankings?.individual ?? [])
            .filter((r) => members.some((m) => m.id === r.id))
            .sort((a, b) => (week ? a.weekly_rank - b.weekly_rank : a.total_rank - b.total_rank))
            .map((r) => [
              week ? r.weekly_rank : r.total_rank,
              r.name,
              week ? r.weekly_points : r.points
            ])
        ])
    ],
    [
      'Classement équipes',
      () =>
        download('classement-equipes' + suffix, [
          ['Rang', 'Équipe', 'Points'],
          ...(d.rankings?.teams ?? [])
            .filter((r) => !team || r.id === team)
            .sort((a, b) => (week ? a.weekly_rank - b.weekly_rank : a.total_rank - b.total_rank))
            .map((r) => [
              week ? r.weekly_rank : r.total_rank,
              r.name,
              week ? r.weekly_points : r.points
            ])
        ])
    ],
    ['Activités', () => void exportRows('activities')],
    ['Bonus', () => void exportRows('bonuses')],
    ['Succès', () => void exportRows('successes')],
    [
      'Bilan global',
      () =>
        download('bilan-global' + suffix, [
          ['Indicateur', 'Valeur'],
          ['Participants', d.participants],
          ['Actifs', d.active],
          ['Équipes', d.teams],
          ['Activités', d.activities],
          ['Points', d.points],
          ['Bonus individuels', d.bonus_points],
          ['Bonus collectifs', d.collective_points],
          ['Succès', d.success_count],
          [],
          ['Sport', 'Quantité', 'Unité', 'Activités', 'Points'],
          ...d.sports.map((s) => [s.label, s.quantity, s.unit, s.activities, s.points])
        ])
    ]
  ] as const
  return (
    <>
      <h3>Exports CSV</h3>
      <label>
        Équipe
        <select value={team} disabled={busy} onChange={(e) => setTeam(e.target.value)}>
          <option value="">Toutes</option>
          {teams.map(([id, n]) => (
            <option key={id} value={id}>
              {n}
            </option>
          ))}
        </select>
      </label>
      <p className="sub">
        Fichiers compatibles avec Excel. Aucun courriel. Le bilan global couvre l’événement entier
        pour la période sélectionnée.
      </p>
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
      <div className="organizer-export-grid">
        {buttons.map(([name, fn]) => (
          <button
            key={name}
            disabled={
              busy ||
              (name === 'Bilan global' && !!team) ||
              (name.startsWith('Classement') && !d.rankings)
            }
            type="button"
            className="outline"
            onClick={fn}
          >
            {name} · CSV
          </button>
        ))}
      </div>
      {busy && <p role="status">Préparation de l’export…</p>}
    </>
  )
}
const permissions = [
  ['rewards', 'Bonus et succès'],
  ['rules', 'Modification des barèmes'],
  ['exports', 'Exports'],
  ['closure', 'Publication, clôture et archivage']
] as const
function ModeratorRow({
  m,
  save,
  busy
}: {
  m: Moderator
  save: (id: string, enabled: boolean, perms: Omit<Permissions, 'manage'>) => Promise<void>
  busy: boolean
}) {
  const [p, setP] = useState<Omit<Permissions, 'manage'>>({
    rewards: m.rewards,
    rules: m.rules,
    exports: m.exports,
    closure: m.closure
  })
  return (
    <div className="admin-block">
      <strong>
        {m.name}
        {m.suspended ? ' · Suspendu' : ''}
      </strong>
      {permissions.map(([key, label]) => (
        <label className="check-label" key={key}>
          <input
            type="checkbox"
            checked={p[key]}
            disabled={busy || m.suspended}
            onChange={(e) => setP((old) => ({ ...old, [key]: e.target.checked }))}
          />
          {label}
        </label>
      ))}
      <div className="admin-actions">
        <button disabled={busy || m.suspended} onClick={() => void save(m.id, true, p)}>
          Enregistrer
        </button>
        <button
          className="outline danger"
          disabled={busy}
          onClick={() => {
            if (confirm('Retirer la modération pour cet événement?')) void save(m.id, false, p)
          }}
        >
          Retirer
        </button>
      </div>
    </div>
  )
}
export function ModeratorPanel({
  cid,
  revision,
  onChange
}: {
  cid: string
  revision: number
  onChange: () => Promise<void>
}) {
  const [q, Q] = useState('')
  const [search, setSearch] = useState('')
  const [local, setLocal] = useState(0)
  const [busy, B] = useState(false)
  const [error, E] = useState('')
  const read = useRead<Moderators>(
    'admin_event_moderators',
    { p_challenge: cid, p_search: search },
    cid + '|' + revision + '|' + local + '|' + search
  )
  async function save(id: string, enabled: boolean, p: Omit<Permissions, 'manage'>) {
    B(true)
    E('')
    try {
      await call('admin_set_event_moderator', {
        p_challenge: cid,
        p_user: id,
        p_enabled: enabled,
        p_rewards: p.rewards,
        p_rules: p.rules,
        p_exports: p.exports,
        p_closure: p.closure
      })
      setLocal((v) => v + 1)
      await onChange()
    } catch (e) {
      E(err(e))
    } finally {
      B(false)
    }
  }
  return (
    <>
      <h3>Modérateurs de l’événement</h3>
      <p className="sub">
        Les modérateurs gèrent les participants, équipes et activités de cet événement. Les
        permissions supplémentaires sont configurables ici.
      </p>
      {error && <p role="alert">{error}</p>}
      <form
        className="admin-actions"
        onSubmit={(e) => {
          e.preventDefault()
          setSearch(q.trim())
        }}
      >
        <label>
          Rechercher un compte par nom
          <input value={q} onChange={(e) => Q(e.target.value)} />
        </label>
        <button disabled={q.trim().length < 2 || busy}>Rechercher</button>
      </form>
      {read.data ? (
        <>
          <div className="organizer-grid">
            {read.data.assigned.map((m) => (
              <ModeratorRow
                key={m.id + '|' + revision + '|' + local}
                m={m}
                save={save}
                busy={busy}
              />
            ))}
          </div>
          {!read.data.assigned.length && <p>Aucun modérateur.</p>}
          {read.data.candidates.map((m) => (
            <div key={m.id} className="section-heading">
              <span>{m.name}</span>
              <button
                disabled={busy}
                onClick={() =>
                  void save(m.id, true, {
                    rewards: false,
                    rules: false,
                    exports: false,
                    closure: false
                  })
                }
              >
                Ajouter
              </button>
            </div>
          ))}
        </>
      ) : (
        <ReadStatus error={read.error} retry={read.retry} />
      )}
    </>
  )
}
export function EventAudit({ cid, revision }: { cid: string; revision: number }) {
  const r = useRead<
    { id: number; at: string; actor: string; action: string; target: string | null }[]
  >('admin_organizer_audit', { p_challenge: cid }, cid + '|' + revision)
  return r.data ? (
    <div className="scroll">
      <table>
        <thead>
          <tr>
            <th>Date</th>
            <th>Gestionnaire</th>
            <th>Action</th>
            <th>Cible</th>
          </tr>
        </thead>
        <tbody>
          {r.data.map((a) => (
            <tr key={a.id}>
              <td>{new Date(a.at).toLocaleString('fr-CA')}</td>
              <td>{a.actor}</td>
              <td>{a.action}</td>
              <td>{a.target}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {!r.data.length && <p>Aucune action répertoriée.</p>}
    </div>
  ) : (
    <ReadStatus error={r.error} retry={r.retry} />
  )
}
export default function OrganizerTools({
  event,
  tab,
  revision,
  busy,
  action,
  onRefresh,
  onActivities
}: {
  event: Event
  tab: string
  revision: number
  busy: boolean
  action: (name: string, data: Record<string, unknown>) => Promise<void>
  onRefresh: () => Promise<void>
  onActivities: (id: string) => void
}) {
  const [week, setWeek] = useState('')
  const r = useRead<Overview>(
    'admin_organizer_overview',
    {
      p_challenge: event.id,
      p_week: week || null,
      p_section:
        tab === 'Participants' ? 'participants' : tab === 'Exports' ? 'exports' : 'dashboard'
    },
    event.id + '|' + tab + '|' + week + '|' + revision
  )
  return (
    <>
      <div className="section-heading">
        <h3>{event.name}</h3>
        <WeekPicker event={event} value={week} onChange={setWeek} />
      </div>
      {r.data ? (
        tab === 'Vue générale' ? (
          <Dashboard d={r.data} />
        ) : tab === 'Participants' ? (
          <ParticipantList
            event={event}
            d={r.data}
            busy={busy}
            action={action}
            onRefresh={onRefresh}
            onActivities={onActivities}
          />
        ) : (
          <ExportCenter event={event} d={r.data} week={week} />
        )
      ) : (
        <ReadStatus error={r.error} retry={r.retry} />
      )}
    </>
  )
}
