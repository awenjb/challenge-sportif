// Coach workspace: schedule, atomic import, individual and collective exports.
import { useRef, useState } from 'react'
import { err, rpc } from './admin-common'
import type { EventCard } from './EventPortal'
import {
  ProgramCalendar,
  ProgramReadStatus,
  ProgramRankingTable,
  SessionDetails,
  useProgramData,
  percent
} from './ProgramViews'
import type { ProgramData } from './ProgramViews'
import {
  addDays,
  monday,
  dateLabel,
  programColumns,
  sessionRow,
  validateProgramRows,
  programExportSections
} from './program-utils.mjs'
import type { ProgramSessionInput, ProgramSession, ProgramRank } from './program-utils.mjs'
import type { ExcelSheet } from './program-xlsx.mjs'
import { Glyph } from './ui'

type SaveResult = { added: number; edited: number; skipped: number }
const emptySession = (date: string): ProgramSessionInput => ({
  session_date: date,
  starts_at: null,
  title: '',
  sport: '',
  unit: 'min',
  target: null,
  description: '',
  intensity: '',
  video_url: '',
  is_rest: false,
  cancelled: false
})
const instructions: ExcelSheet = {
  name: 'Instructions',
  rows: [
    ['Colonne', 'Consigne'],
    ['Date', 'Date Excel ou AAAA-MM-JJ, dans les dates du programme.'],
    ['Heure', 'Facultative, HH:MM ou heure Excel.'],
    ['Séance', 'Nom de la séance, obligatoire.'],
    [
      'Sport · Objectif · Unité',
      'Obligatoires sauf pour une journée de repos. Objectif numérique positif.'
    ],
    ['Description · Intensité · Vidéo', 'Facultatifs. Le lien doit commencer par https://.'],
    [
      'Repos · Annulée',
      'Oui ou Non. Les séances de repos et annulées ne comptent pas dans l’assiduité.'
    ],
    [
      'Identifiant',
      'Laisser vide pour une nouvelle séance. Conserver celui d’une séance exportée pour la modifier. Ne jamais copier les identifiants d’un autre programme.'
    ],
    [
      'Importation',
      'Les séances identiques sont ignorées; aucune séance absente du fichier n’est supprimée. Les séances déjà déclarées sont verrouillées. Pas de formules.'
    ]
  ]
}

export function ProgramCreate({ onCreated }: { onCreated: (id: string) => Promise<void> }) {
  const [name, setName] = useState('')
  const [starts, setStarts] = useState('')
  const [ends, setEnds] = useState('')
  const [description, setDescription] = useState('')
  const [mode, setMode] = useState('public')
  const [ranking, setRanking] = useState(true)
  const [created, setCreated] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  async function create() {
    if (busy) return
    setBusy(true)
    setError('')
    try {
      const id =
        created ||
        (await rpc<string>('admin_create_program', {
          p_name: name,
          p_start: starts,
          p_end: ends,
          p_description: description,
          p_mode: mode,
          p_ranking: ranking
        }))
      setCreated(id)
      await onCreated(id)
    } catch (e) {
      setError(err(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault()
        void create()
      }}
    >
      <h3>Créer un programme d’entraînement</h3>
      <p className="sub">
        Un programme commun pour les inscrits. Les séances et les objectifs seront configurés
        ensuite dans le calendrier.
      </p>
      <label>
        Nom du programme
        <input
          required
          maxLength={100}
          disabled={busy || !!created}
          value={name}
          onChange={(e) => setName(e.target.value)}
        />
      </label>
      <div className="fields">
        <label>
          Début
          <input
            type="date"
            required
            disabled={busy || !!created}
            value={starts}
            onChange={(e) => setStarts(e.target.value)}
          />
        </label>
        <label>
          Fin
          <input
            type="date"
            required
            min={starts}
            disabled={busy || !!created}
            value={ends}
            onChange={(e) => setEnds(e.target.value)}
          />
        </label>
      </div>
      <label>
        Description
        <textarea
          rows={3}
          maxLength={3000}
          disabled={busy || !!created}
          value={description}
          onChange={(e) => setDescription(e.target.value)}
        />
      </label>
      <label>
        Accès
        <select disabled={busy || !!created} value={mode} onChange={(e) => setMode(e.target.value)}>
          <option value="public">Public</option>
          <option value="private">Privé (invitation)</option>
        </select>
      </label>
      <label className="check-label">
        <input
          type="checkbox"
          checked={ranking}
          disabled={busy || !!created}
          onChange={(e) => setRanking(e.target.checked)}
        />{' '}
        Afficher le classement d’assiduité aux participants
      </label>
      {error && (
        <p className="admin-error" role="alert">
          {error}
        </p>
      )}
      <button disabled={busy}>{created ? 'Actualiser le brouillon' : 'Créer le brouillon'}</button>
    </form>
  )
}

function SessionEditor({
  initial,
  event,
  busy,
  onSave,
  onCancel
}: {
  initial: ProgramSessionInput
  event: EventCard
  busy: boolean
  onSave: (s: ProgramSessionInput) => void
  onCancel: () => void
}) {
  const [draft, setDraft] = useState(initial)
  const set = <K extends keyof ProgramSessionInput>(key: K, value: ProgramSessionInput[K]) =>
    setDraft((s) => ({ ...s, [key]: value }))
  return (
    <form
      className="program-editor"
      onSubmit={(e) => {
        e.preventDefault()
        onSave({
          ...draft,
          title: draft.title.trim(),
          sport: draft.is_rest ? '' : draft.sport.trim(),
          unit: draft.is_rest ? '' : draft.unit.trim(),
          target: draft.is_rest ? null : draft.target
        })
      }}
    >
      <h3>{draft.id ? 'Modifier la séance' : 'Nouvelle séance'}</h3>
      <div className="fields">
        <label>
          Date
          <input
            type="date"
            required
            min={event.starts_on}
            max={event.ends_on}
            value={draft.session_date}
            disabled={busy}
            onChange={(e) => set('session_date', e.target.value)}
          />
        </label>
        <label>
          Heure (facultative)
          <input
            type="time"
            value={draft.starts_at?.slice(0, 5) ?? ''}
            disabled={busy}
            onChange={(e) => set('starts_at', e.target.value || null)}
          />
        </label>
      </div>
      <label>
        Titre
        <input
          required
          maxLength={120}
          value={draft.title}
          disabled={busy}
          onChange={(e) => set('title', e.target.value)}
        />
      </label>
      <div className="admin-actions">
        <label className="check-label">
          <input
            type="checkbox"
            checked={draft.is_rest}
            disabled={busy}
            onChange={(e) => {
              set('is_rest', e.target.checked)
              if (e.target.checked && !draft.title) set('title', 'Repos')
            }}
          />{' '}
          Repos
        </label>
        <label className="check-label">
          <input
            type="checkbox"
            checked={draft.cancelled}
            disabled={busy}
            onChange={(e) => set('cancelled', e.target.checked)}
          />{' '}
          Annulée
        </label>
      </div>
      {!draft.is_rest && (
        <div className="fields">
          <label>
            Sport
            <input
              required
              maxLength={100}
              list="program-sports"
              disabled={busy}
              value={draft.sport}
              onChange={(e) => set('sport', e.target.value)}
            />
            <datalist id="program-sports">
              {[
                'Course',
                'Vélo',
                'Aviron',
                'Natation',
                'Marche',
                'Randonnée',
                'Musculation',
                'Ergomètre',
                'Yoga',
                'Étirements',
                'Entraînement en circuit',
                'Ski de fond',
                'Escalade',
                'Pilates'
              ].map((s) => (
                <option key={s} value={s} />
              ))}
            </datalist>
          </label>
          <label>
            Objectif
            <input
              required
              type="number"
              step="any"
              min="0.000001"
              max="1000000"
              disabled={busy}
              value={draft.target ?? ''}
              onChange={(e) => set('target', e.target.value === '' ? null : Number(e.target.value))}
            />
          </label>
          <label>
            Unité
            <input
              required
              maxLength={20}
              list="program-units"
              disabled={busy}
              value={draft.unit}
              onChange={(e) => set('unit', e.target.value)}
            />
            <datalist id="program-units">
              {['min', 'h', 'km', 'm', 'rép.', 's', 'séance'].map((s) => (
                <option key={s} value={s} />
              ))}
            </datalist>
          </label>
        </div>
      )}
      <label>
        Consignes et détail de la séance
        <textarea
          rows={4}
          maxLength={5000}
          disabled={busy}
          value={draft.description}
          onChange={(e) => set('description', e.target.value)}
        />
      </label>
      <div className="fields">
        <label>
          Intensité (facultative)
          <input
            maxLength={100}
            disabled={busy}
            value={draft.intensity}
            onChange={(e) => set('intensity', e.target.value)}
          />
        </label>
        <label>
          Vidéo (HTTPS, facultative)
          <input
            type="url"
            pattern="https://.*"
            maxLength={500}
            disabled={busy}
            value={draft.video_url}
            onChange={(e) => set('video_url', e.target.value)}
          />
        </label>
      </div>
      <div className="admin-actions">
        <button disabled={busy}>Enregistrer la séance</button>
        <button type="button" className="outline" disabled={busy} onClick={onCancel}>
          Annuler
        </button>
      </div>
    </form>
  )
}

type ProgramExport = ProgramData & {
  activities: { session_id: string; user_id: string; quantity: number; updated_at: string }[]
}
async function exportParticipants(data: ProgramExport) {
  const schedule = data.sessions.filter((s) => !s.is_rest && !s.cancelled)
  const memberById = new Map(data.ranking.map((r) => [r.user_id, r]))
  const sessionById = new Map(schedule.map((s) => [s.id, s]))
  const actual = new Map(data.activities.map((a) => [a.user_id + '|' + a.session_id, a.quantity]))
  const summary: ExcelSheet = {
    name: 'Assiduité',
    rows: [
      ['Rang', 'Participant', 'Séances prévues', 'Terminées', 'Partielles', 'Assiduité (%)'],
      ...data.ranking.map((r) => [
        r.rank ?? '',
        r.name,
        r.planned,
        r.completed,
        r.partial,
        r.adherence ?? ''
      ])
    ]
  }
  const sheets: ExcelSheet[] = [
    { name: 'Programme', rows: [programColumns, ...data.sessions.map((s) => sessionRow(s))] },
    summary
  ]
  const eligible = data.activities.filter(
    (a) => memberById.has(a.user_id) && sessionById.has(a.session_id)
  )
  const { includeMatrix, includeDeclarations } = programExportSections(
    data.sessions.length,
    data.ranking.length,
    schedule.length,
    eligible.length
  )
  if (includeMatrix) {
    sheets.push({
      name: 'Suivi par séance (%)',
      rows: [
        ['Participant', ...schedule.map((s) => s.session_date + ' ' + s.title)],
        ...data.ranking.map((r) => [
          r.name,
          ...schedule.map((s) =>
            s.session_date > data.today
              ? ''
              : 100 * Math.min(1, (actual.get(r.user_id + '|' + s.id) ?? 0) / Number(s.target))
          )
        ])
      ]
    })
  }
  if (!includeMatrix || !includeDeclarations)
    sheets.push({
      name: 'Informations',
      rows: [
        ['Export'],
        [
          !includeMatrix && !includeDeclarations
            ? 'Données détaillées trop volumineuses : seul le calendrier et le bilan d’assiduité sont inclus.'
            : !includeMatrix
              ? 'Suivi par séance trop volumineux : les déclarations détaillées sont incluses à la place.'
              : 'Déclarations trop volumineuses : le suivi par séance (%) est inclus à la place.'
        ]
      ]
    })
  if (includeDeclarations) {
    sheets.push({
      name: 'Déclarations',
      rows: [
        [
          'Participant',
          'Date',
          'Séance',
          'Sport',
          'Quantité',
          'Unité',
          'Objectif',
          'Réalisation (%)'
        ],
        ...eligible.map((a) => {
          const s = sessionById.get(a.session_id)!
          return [
            memberById.get(a.user_id)!.name,
            s.session_date,
            s.title,
            s.sport,
            a.quantity,
            s.unit,
            s.target ?? '',
            100 * Math.min(1, a.quantity / Number(s.target))
          ]
        })
      ]
    })
  }
  const { downloadWorkbook } = await import('./program-xlsx.mjs')
  downloadWorkbook('bilan-programme', sheets)
}

export default function ProgramAdmin({
  event,
  view,
  onChange
}: {
  event: EventCard
  view: 'schedule' | 'participants'
  onChange: () => Promise<void>
}) {
  const read = useProgramData(event.id, true)
  const [selectedId, setSelectedId] = useState('')
  const [editor, setEditor] = useState<ProgramSessionInput | null>(null)
  const [period, setPeriod] = useState(monday(event.starts_on))
  const [targetWeek, setTargetWeek] = useState('')
  const [sourceWeek, setSourceWeek] = useState('')
  const [imported, setImported] = useState<{
    sessions: ProgramSessionInput[]
    errors: string[]
    file: string
  } | null>(null)
  const [busy, setBusy] = useState(false)
  const [importing, setImporting] = useState(false)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const lock = useRef(false)
  const uploadRevision = useRef(0)
  const data = read.data
  const writable = !event.archived && event.status !== 'closed'
  const selected = data?.sessions.find((s) => s.id === selectedId)
  const formDate =
    period < event.starts_on ? event.starts_on : period > event.ends_on ? event.ends_on : period
  async function run(fn: () => Promise<unknown>, success: string, refresh = true) {
    if (lock.current) return false
    lock.current = true
    setBusy(true)
    setError('')
    setMessage('')
    try {
      await fn()
      setMessage(success)
      if (refresh) read.refresh()
      return true
    } catch (e) {
      setError(err(e))
      return false
    } finally {
      lock.current = false
      setBusy(false)
    }
  }
  async function save(rows: ProgramSessionInput[]) {
    let result: SaveResult | undefined
    const ok = await run(async () => {
      result = await rpc<SaveResult>('admin_program_save_sessions', {
        p_challenge: event.id,
        p_rows: rows
      })
    }, 'Programme enregistré.')
    if (ok && result)
      setMessage(
        result.added +
          ' ajoutée(s), ' +
          result.edited +
          ' modifiée(s), ' +
          result.skipped +
          ' inchangée(s).'
      )
    return ok
  }
  async function importFile(file: File) {
    const rev = ++uploadRevision.current
    setImporting(true)
    setImported(null)
    setError('')
    setMessage('')
    try {
      if (!/\.xlsx$/i.test(file.name) || file.size > 10 * 1024 * 1024)
        throw Error('Choisis un fichier .xlsx de 10 Mo maximum.')
      const { readWorkbook } = await import('./program-xlsx.mjs')
      const book = await readWorkbook(await file.arrayBuffer())
      const preview = validateProgramRows(book.rows, event.starts_on, event.ends_on, book.date1904)
      if (rev === uploadRevision.current) setImported({ ...preview, file: file.name })
    } catch (e) {
      if (rev === uploadRevision.current) setError(err(e))
    } finally {
      if (rev === uploadRevision.current) setImporting(false)
    }
  }
  async function exportSchedule(template = false) {
    try {
      const { downloadWorkbook } = await import('./program-xlsx.mjs')
      downloadWorkbook(template ? 'modele-programme' : 'programme-entrainement', [
        {
          name: 'Programme',
          rows: [
            programColumns,
            ...(template ? [] : (data?.sessions ?? []).map((s) => sessionRow(s)))
          ]
        },
        instructions
      ])
    } catch (e) {
      setError(err(e))
    }
  }
  function copyWeek() {
    if (!data || !(sourceWeek || period) || !targetWeek) return
    const from = monday(sourceWeek || period),
      to = monday(targetWeek)
    const days = (Date.parse(to) - Date.parse(from)) / 86400000
    if (!days) {
      setError('Choisis une autre semaine.')
      return
    }
    const rows = data.sessions
      .filter((s) => monday(s.session_date) === from)
      .map((s) => ({
        ...s,
        id: undefined,
        session_date: addDays(s.session_date, days),
        cancelled: false,
        locked: undefined
      }))
    if (!rows.length) {
      setError('Aucune séance dans la semaine source.')
      return
    }
    if (rows.some((s) => s.session_date < event.starts_on || s.session_date > event.ends_on)) {
      setError('Les séances copiées sortiraient des dates du programme.')
      return
    }
    void save(rows)
  }
  async function manageMember(r: ProgramRank, action: 'rename' | 'remove') {
    const value = prompt(
      action === 'rename'
        ? 'Nom affiché dans cet événement'
        : 'Cette action retire l’inscription et toutes les déclarations de ce participant. Saisis son nom exact pour confirmer.',
      action === 'rename' ? r.name : ''
    )
    if (value === null || (action === 'remove' && value !== r.name)) return
    const ok = await run(
      () =>
        rpc('admin_manage_participant', {
          p_challenge: event.id,
          p_user: r.user_id,
          p_action: action,
          p_name: value
        }),
      'Participant actualisé.'
    )
    if (ok)
      try {
        await onChange()
      } catch (e) {
        setError('Modification enregistrée, actualisation incomplète : ' + err(e))
      }
  }
  if (!data) return <ProgramReadStatus error={read.error} retry={read.refresh} />
  return (
    <div className="program-admin">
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
      {view === 'participants' ? (
        <>
          <div className="section-heading">
            <h3>Suivi des participants ({data.ranking.length})</h3>
            {data.can_export && (
              <button
                type="button"
                disabled={busy}
                className="outline"
                onClick={() =>
                  void run(
                    async () =>
                      exportParticipants(
                        await rpc<ProgramExport>('admin_program_export', { p_challenge: event.id })
                      ),
                    'Export Excel préparé.',
                    false
                  )
                }
              >
                Exporter le bilan Excel
              </button>
            )}
          </div>
          <p className="sub">
            Le suivi est visible aux gestionnaires, même lorsque le classement participant est
            désactivé.
          </p>
          <label className="check-label">
            <input
              type="checkbox"
              disabled={!writable || busy || read.loading}
              checked={data.ranking_enabled}
              onChange={(e) => {
                const enabled = e.target.checked
                void run(
                  () =>
                    rpc('admin_program_set_ranking', { p_challenge: event.id, p_enabled: enabled }),
                  'Visibilité actualisée.'
                )
              }}
            />{' '}
            Afficher le classement d’assiduité aux participants
          </label>
          <ProgramRankingTable
            ranking={data.ranking}
            managerActions={
              writable
                ? (r) => (
                    <div className="admin-actions">
                      <button
                        className="outline"
                        disabled={busy}
                        type="button"
                        onClick={() => void manageMember(r, 'rename')}
                      >
                        Renommer
                      </button>
                      <button
                        className="outline danger"
                        disabled={busy}
                        type="button"
                        onClick={() => void manageMember(r, 'remove')}
                      >
                        Retirer
                      </button>
                    </div>
                  )
                : undefined
            }
          />
        </>
      ) : (
        <>
          <div className="section-heading">
            <h3>Calendrier du programme · {data.sessions.length} séance(s)</h3>
            <button
              className="outline"
              type="button"
              disabled={read.loading}
              onClick={read.refresh}
            >
              <Glyph name="refresh" size={16} /> Actualiser
            </button>
          </div>
          {!writable && <p className="notice">Programme en lecture seule.</p>}
          <div className="program-visibility-settings">
            <label className="check-label">
              <input
                type="checkbox"
                disabled={!writable || busy || read.loading}
                checked={!!data.hide_future_weeks}
                onChange={(e) => {
                  const hide = e.target.checked
                  void run(
                    () =>
                      rpc('admin_program_set_week_visibility', {
                        p_challenge: event.id,
                        p_hide: hide
                      }),
                    'Visibilité du programme actualisée.'
                  )
                }}
              />
              Masquer les semaines à venir aux participants
            </label>
            <p className="sub">
              {data.hide_future_weeks
                ? 'Les participants voient la semaine en cours et les précédentes. Les suivantes deviennent visibles automatiquement le lundi (heure de Montréal).'
                : 'Les participants voient toutes les semaines du programme.'}{' '}
              Le coach conserve l’accès à l’intégralité du calendrier.
            </p>
          </div>
          <div className="admin-actions">
            {writable && (
              <button
                type="button"
                disabled={busy}
                onClick={() => setEditor(emptySession(formDate))}
              >
                <Glyph name="plus" /> Ajouter une séance
              </button>
            )}
            <button type="button" className="outline" onClick={() => exportSchedule(true)}>
              Modèle Excel
            </button>
            <button type="button" className="outline" onClick={() => exportSchedule()}>
              Exporter le programme
            </button>
            {writable && (
              <label className="program-file-label">
                {importing ? 'Lecture du fichier…' : 'Importer Excel'}
                <input
                  type="file"
                  accept=".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                  disabled={busy || importing}
                  onChange={(e) => {
                    const file = e.target.files?.[0]
                    e.target.value = ''
                    if (file) void importFile(file)
                  }}
                />
              </label>
            )}
          </div>
          {imported && (
            <div className="admin-block program-import-preview">
              <h3>Aperçu : {imported.file}</h3>
              <p>
                {imported.sessions.length} séance(s) valide(s) · {imported.errors.length} erreur(s)
              </p>
              {!!imported.errors.length && (
                <ul className="admin-error">
                  {imported.errors.slice(0, 30).map((e, i) => (
                    <li key={i}>{e}</li>
                  ))}
                </ul>
              )}
              <div className="scroll">
                <table>
                  <thead>
                    <tr>
                      <th>Date</th>
                      <th>Séance</th>
                      <th>Sport</th>
                      <th>Objectif</th>
                      <th>Opération</th>
                    </tr>
                  </thead>
                  <tbody>
                    {imported.sessions.slice(0, 20).map((s, i) => (
                      <tr key={i}>
                        <td>{dateLabel(s.session_date)}</td>
                        <td>{s.title}</td>
                        <td>{s.sport || 'Repos'}</td>
                        <td>
                          {s.target ?? '—'} {s.unit}
                        </td>
                        <td>{s.id ? 'Actualiser / ignorer' : 'Ajouter / ignorer'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              {imported.sessions.length > 20 && (
                <p className="sub">Aperçu des 20 premières séances.</p>
              )}
              <p className="sub">
                L’opération est atomique. Aucune séance absente du fichier n’est supprimée; une
                séance déjà déclarée ne peut pas être modifiée.
              </p>
              <div className="admin-actions">
                <button
                  disabled={
                    busy || !writable || !!imported.errors.length || !imported.sessions.length
                  }
                  type="button"
                  onClick={async () => {
                    if (await save(imported.sessions)) setImported(null)
                  }}
                >
                  Confirmer l’importation
                </button>
                <button
                  type="button"
                  className="outline"
                  disabled={busy}
                  onClick={() => setImported(null)}
                >
                  Annuler
                </button>
              </div>
            </div>
          )}
          <ProgramCalendar
            event={event}
            sessions={data.sessions}
            today={data.today}
            selectedId={selectedId}
            onSelect={(id) => {
              setSelectedId(id)
              setEditor(null)
            }}
            manager
            onPeriodChange={setPeriod}
          />
          {selected && (
            <SessionDetails session={selected} today={data.today} manager>
              {writable && (
                <div className="admin-actions">
                  <button
                    type="button"
                    className="outline"
                    disabled={busy || selected.locked}
                    onClick={() => setEditor({ ...selected })}
                  >
                    Modifier
                  </button>
                  <button
                    type="button"
                    className="outline"
                    disabled={busy}
                    onClick={() =>
                      setEditor({
                        ...selected,
                        id: undefined,
                        cancelled: false,
                        session_date:
                          selected.session_date < event.ends_on
                            ? addDays(selected.session_date, 1)
                            : selected.session_date
                      })
                    }
                  >
                    Dupliquer
                  </button>
                  <button
                    type="button"
                    className="outline danger"
                    disabled={busy || selected.locked}
                    onClick={async () => {
                      if (
                        confirm('Supprimer cette séance?') &&
                        (await run(
                          () =>
                            rpc('admin_program_remove_session', {
                              p_challenge: event.id,
                              p_session: selected.id
                            }),
                          'Séance supprimée.'
                        ))
                      ) {
                        setSelectedId('')
                        setEditor(null)
                      }
                    }}
                  >
                    Supprimer
                  </button>
                  {selected.locked && (
                    <p className="sub">
                      Séance verrouillée car au moins un participant l’a déclarée.
                    </p>
                  )}
                </div>
              )}
            </SessionDetails>
          )}
          {editor && (
            <SessionEditor
              key={(editor.id ?? 'new') + '|' + editor.session_date + '|' + editor.title}
              initial={editor}
              event={event}
              busy={busy}
              onCancel={() => setEditor(null)}
              onSave={async (s) => {
                if (await save([s])) setEditor(null)
              }}
            />
          )}
          {writable && (
            <details className="admin-block">
              <summary>Dupliquer une semaine</summary>
              <p className="sub">
                Les séances sont copiées vers une nouvelle semaine (sans déclarations). Les dates
                hors programme et les doublons sont refusés.
              </p>
              <div className="fields">
                <label>
                  Semaine source
                  <input
                    type="date"
                    value={sourceWeek || period}
                    onChange={(e) => setSourceWeek(e.target.value)}
                  />
                </label>
                <label>
                  Semaine cible
                  <input
                    type="date"
                    value={targetWeek}
                    onChange={(e) => setTargetWeek(e.target.value)}
                  />
                </label>
              </div>
              <button
                type="button"
                className="outline"
                disabled={busy || !targetWeek}
                onClick={copyWeek}
              >
                Dupliquer la semaine
              </button>
            </details>
          )}
        </>
      )}
    </div>
  )
}
