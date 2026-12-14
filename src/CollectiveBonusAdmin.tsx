import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useRef, useState } from 'react'
import { db } from './supabase'
import { orderSports } from './sports-order.mjs'
import {
  collectiveCriteria,
  collectiveCondition,
  collectiveParticipationLabel,
  collectiveParticipationLabels
} from './collective-bonuses'
import type {
  CollectiveCriterion,
  CollectiveFrequency,
  CollectiveParticipation
} from './collective-bonuses'
type Edition = {
  id: string
  starts_on: string
  ends_on: string
  status: string
  archived?: boolean
}
type Sport = { id: string; label: string; unit: string }
type Rule = {
  id: string | null
  title: string
  description: string
  criterion: CollectiveCriterion
  rule_id: string | null
  threshold: number
  points: number
  starts_on: string
  ends_on: string
  weekdays: number[]
  frequency: CollectiveFrequency
  visible: boolean
  enabled: boolean
  participation_mode?: CollectiveParticipation
  minimum_members?: number
}
const initial = (e: Edition): Rule => ({
  id: null,
  title: '',
  description: '',
  criterion: 'first_activity',
  rule_id: null,
  threshold: 1,
  points: 50,
  starts_on: e.starts_on,
  ends_on: e.ends_on,
  weekdays: [1, 2, 3, 4, 5, 6, 7],
  frequency: 'once',
  visible: true,
  enabled: true,
  participation_mode: 'all',
  minimum_members: 2
})
const days = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.']
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  if (!db) throw Error('Supabase non configuré')
  const { data, error } = await db.rpc(name, args)
  if (error) throw error
  return data as T
}
export default function CollectiveBonusAdmin({
  edition,
  sports,
  onChange
}: {
  edition: Edition
  sports: Sport[]
  onChange: () => Promise<void>
}) {
  const [rows, setRows] = useState<Rule[]>([])
  const [form, setForm] = useState(initial(edition))
  const [loading, setLoading] = useState(true)
  const [busy, setBusy] = useState(false)
  const [loaded, setLoaded] = useState(false)
  const [rev, setRev] = useState(0)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const editor = useRef<HTMLDetailsElement>(null)
  const locked = !!edition.archived || edition.status === 'closed',
    disabled = locked || busy || loading || !loaded
  const change = <K extends keyof Rule>(key: K, value: Rule[K]) =>
    setForm((old) => ({ ...old, [key]: value }))
  useEffect(() => {
    let live = true
    setLoading(true)
    setError('')
    rpc<Rule[]>('admin_collective_bonuses', { p_challenge: edition.id })
      .then((r) => {
        if (live) {
          setRows(r)
          setLoaded(true)
        }
      })
      .catch((e) => {
        if (live) {
          setError(err(e))
          setLoaded(false)
        }
      })
      .finally(() => {
        if (live) setLoading(false)
      })
    return () => {
      live = false
    }
  }, [edition.id, rev])
  async function run(action: () => Promise<unknown>) {
    if (disabled) return
    setBusy(true)
    setError('')
    setMessage('')
    try {
      await action()
      setMessage('Modification enregistrée.')
      setLoading(true)
      setRev((v) => v + 1)
      try {
        await onChange()
      } catch (e) {
        setError('Enregistré, mais actualisation incomplète : ' + err(e))
      }
    } catch (e) {
      setError(err(e))
    } finally {
      setBusy(false)
    }
  }
  const hasSport = ['first_activity', 'activity', 'activity_count'].includes(form.criterion),
    sport = sports.find((s) => s.id === form.rule_id),
    decimal = form.criterion === 'sport_points' || (form.criterion === 'activity' && !!sport)
  return (
    <>
      <h3>Bonus collectifs</h3>
      <p>
        Points attribués une seule fois à l’équipe quand le nombre requis de membres remplit le
        critère. Les scores individuels restent inchangés.
      </p>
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
      {loading && !loaded ? (
        <p>Chargement…</p>
      ) : !loaded ? (
        <button type="button" className="outline" onClick={() => setRev((v) => v + 1)}>
          Réessayer
        </button>
      ) : (
        <>
          <details ref={editor} className="bonus-create">
            <summary>
              {form.id ? 'Modifier le bonus collectif' : 'Créer un bonus collectif'}
            </summary>
            <form
              className="admin-block"
              onSubmit={(e) => {
                e.preventDefault()
                if (
                  disabled ||
                  !form.weekdays.length ||
                  !confirm(
                    'Enregistrer ce bonus? Les points collectifs existants seront recalculés.'
                  )
                )
                  return
                void run(async () => {
                  await rpc('admin_save_collective_bonus', {
                    p_challenge: edition.id,
                    p_id: form.id,
                    p_title: form.title,
                    p_description: form.description,
                    p_criterion: form.criterion,
                    p_rule: hasSport ? form.rule_id : null,
                    p_threshold: ['first_activity', 'same_day'].includes(form.criterion)
                      ? 1
                      : form.threshold,
                    p_points: form.points,
                    p_start: form.starts_on,
                    p_end: form.ends_on,
                    p_weekdays: form.weekdays,
                    p_frequency: form.frequency,
                    p_visible: form.visible,
                    p_participation_mode:
                      form.criterion === 'team_size' ? 'all' : (form.participation_mode ?? 'all'),
                    p_minimum_members:
                      form.criterion !== 'team_size' && form.participation_mode === 'fixed'
                        ? (form.minimum_members ?? 2)
                        : 2
                  })
                  setForm(initial(edition))
                })
              }}
            >
              <label>
                Nom du bonus
                <input
                  required
                  maxLength={100}
                  disabled={disabled}
                  value={form.title}
                  onChange={(e) => change('title', e.target.value)}
                />
              </label>
              <label>
                Description
                <textarea
                  maxLength={2000}
                  disabled={disabled}
                  value={form.description}
                  onChange={(e) => change('description', e.target.value)}
                />
              </label>
              {form.criterion !== 'team_size' && (
                <>
                  <label>
                    Participation minimale
                    <select
                      value={form.participation_mode ?? 'all'}
                      disabled={disabled}
                      onChange={(e) =>
                        change('participation_mode', e.target.value as CollectiveParticipation)
                      }
                    >
                      {Object.entries(collectiveParticipationLabels).map(([k, v]) => (
                        <option key={k} value={k}>
                          {v}
                        </option>
                      ))}
                    </select>
                  </label>
                  {form.participation_mode === 'fixed' && (
                    <label>
                      Nombre de membres requis
                      <input
                        type="number"
                        required
                        min={2}
                        max={1000000}
                        step={1}
                        disabled={disabled}
                        value={form.minimum_members ?? 2}
                        onChange={(e) => change('minimum_members', Number(e.target.value))}
                      />
                    </label>
                  )}
                  {form.participation_mode === 'half' && (
                    <p className="sub">
                      La moitié est arrondie à l’entier supérieur, avec un minimum de deux membres.
                    </p>
                  )}
                </>
              )}
              <label>
                Critère
                <select
                  value={form.criterion}
                  disabled={disabled}
                  onChange={(e) =>
                    setForm((old) => ({
                      ...old,
                      criterion: e.target.value as CollectiveCriterion,
                      rule_id: null,
                      threshold: ['first_activity', 'same_day'].includes(e.target.value) ? 1 : 3,
                      frequency: 'once'
                    }))
                  }
                >
                  {Object.entries(collectiveCriteria).map(([k, v]) => (
                    <option key={k} value={k}>
                      {v}
                    </option>
                  ))}
                </select>
              </label>
              {hasSport && (
                <label>
                  Sport
                  <select
                    value={form.rule_id ?? ''}
                    disabled={disabled}
                    onChange={(e) =>
                      setForm((old) => ({
                        ...old,
                        rule_id: e.target.value || null,
                        threshold: old.criterion === 'first_activity' ? 1 : 3
                      }))
                    }
                  >
                    <option value="">Tous les sports</option>
                    {orderSports(sports).map((s) => (
                      <option key={s.id} value={s.id}>
                        {s.label}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              <div className="fields">
                {!['first_activity', 'same_day'].includes(form.criterion) && (
                  <label>
                    {form.criterion === 'team_size'
                      ? 'Nombre minimum de membres'
                      : 'Seuil par membre'}{' '}
                    {form.criterion === 'activity' && sport ? '(' + sport.unit + ')' : ''}
                    <input
                      required
                      type="number"
                      min={form.criterion === 'team_size' ? 2 : decimal ? 0.01 : 1}
                      max={
                        form.criterion === 'weekly_days'
                          ? 7
                          : form.criterion === 'streak'
                            ? 366
                            : 1000000
                      }
                      step={decimal ? 'any' : 1}
                      disabled={disabled}
                      value={form.threshold || ''}
                      onChange={(e) => change('threshold', Number(e.target.value))}
                    />
                  </label>
                )}
                <label>
                  Points pour l’équipe
                  <input
                    required
                    type="number"
                    min="0.01"
                    max="1000"
                    step="0.01"
                    disabled={disabled}
                    value={form.points || ''}
                    onChange={(e) => change('points', Number(e.target.value))}
                  />
                </label>
              </div>
              <div className="fields">
                <label>
                  Du (inclus)
                  <input
                    type="date"
                    required
                    min={edition.starts_on}
                    max={edition.ends_on}
                    value={form.starts_on}
                    disabled={disabled}
                    onChange={(e) => change('starts_on', e.target.value)}
                  />
                </label>
                <label>
                  Au (inclus)
                  <input
                    type="date"
                    required
                    min={form.starts_on}
                    max={edition.ends_on}
                    value={form.ends_on}
                    disabled={disabled}
                    onChange={(e) => change('ends_on', e.target.value)}
                  />
                </label>
              </div>
              <fieldset className="group-field">
                <legend>Jours admissibles</legend>
                <div className="group-peers">
                  {days.map((d, i) => (
                    <label key={d} className="check-label">
                      <input
                        type="checkbox"
                        checked={form.weekdays.includes(i + 1)}
                        disabled={disabled}
                        onChange={(e) =>
                          change(
                            'weekdays',
                            e.target.checked
                              ? [...form.weekdays, i + 1].sort((a, b) => a - b)
                              : form.weekdays.filter((v) => v !== i + 1)
                          )
                        }
                      />
                      {d}
                    </label>
                  ))}
                </div>
              </fieldset>
              <label>
                Fréquence
                <select
                  value={form.frequency}
                  disabled={disabled}
                  onChange={(e) => change('frequency', e.target.value as CollectiveFrequency)}
                >
                  <option value="once">Une fois sur toute la période</option>
                  {!['first_activity', 'streak', 'weekly_days', 'team_size'].includes(
                    form.criterion
                  ) && <option value="daily">Une fois par jour</option>}
                  {!['first_activity', 'streak', 'team_size'].includes(form.criterion) && (
                    <option value="weekly">Une fois par semaine</option>
                  )}
                </select>
              </label>
              <label className="check-label">
                <input
                  type="checkbox"
                  checked={form.visible}
                  disabled={disabled}
                  onChange={(e) => change('visible', e.target.checked)}
                />
                Afficher la progression dans l’onglet Équipe
              </label>
              {form.criterion === 'team_size' && (
                <p className="sub">
                  Le bonus est attribué une fois à l’équipe dès que sa taille atteint le seuil, sans
                  activité requise.
                </p>
              )}
              <p className="sub">
                Les points sont recalculés si une activité ou la composition de l’équipe change. Les
                bonus collectifs ne comptent pas dans les autres critères.
              </p>
              <div className="admin-actions">
                <button disabled={disabled || !form.weekdays.length}>
                  {form.id ? 'Enregistrer' : 'Créer le bonus collectif'}
                </button>
                {form.id && (
                  <button
                    type="button"
                    className="outline"
                    disabled={busy}
                    onClick={() => setForm(initial(edition))}
                  >
                    Annuler
                  </button>
                )}
              </div>
            </form>
          </details>
          <h3>Bonus collectifs créés ({rows.length})</h3>
          {!rows.length && <p>Aucun bonus collectif créé.</p>}
          {rows.map((r) => {
            const s = sports.find((s) => s.id === r.rule_id)
            return (
              <article className="admin-block" key={r.id}>
                <h3>
                  {r.title} · +{r.points} pts pour l’équipe
                </h3>
                <p>
                  {collectiveCondition(r.criterion, r.threshold, s?.label, s?.unit)}
                  {r.criterion !== 'team_size' ? ' par membre' : ''}
                </p>
                {r.criterion !== 'team_size' && (
                  <p>{collectiveParticipationLabel(r.participation_mode, r.minimum_members)}</p>
                )}
                <p>
                  {formatDateRange(r.starts_on, r.ends_on)} ·{' '}
                  {r.frequency === 'once'
                    ? 'Unique'
                    : r.frequency === 'weekly'
                      ? 'Hebdomadaire'
                      : 'Quotidien'}{' '}
                  · {r.enabled ? 'Activé' : 'Désactivé'} · {r.visible ? 'Visible' : 'Masqué'}
                </p>
                {r.description && <p>{r.description}</p>}
                <div className="admin-actions">
                  <button
                    type="button"
                    className="outline"
                    disabled={disabled}
                    onClick={() => {
                      setForm({ ...r })
                      if (editor.current) {
                        editor.current.open = true
                        editor.current.scrollIntoView({ block: 'start', behavior: 'smooth' })
                      }
                    }}
                  >
                    Modifier
                  </button>
                  <button
                    type="button"
                    className={r.enabled ? 'outline' : 'reward-reactivate'}
                    disabled={disabled}
                    onClick={() => {
                      if (
                        confirm(
                          r.enabled
                            ? 'Désactiver ce bonus et retirer ses points?'
                            : 'Réactiver ce bonus et recalculer les scores?'
                        )
                      )
                        void run(() =>
                          rpc('admin_set_collective_bonus_enabled', {
                            p_challenge: edition.id,
                            p_id: r.id,
                            p_enabled: !r.enabled
                          })
                        )
                    }}
                  >
                    {r.enabled ? 'Désactiver' : 'Réactiver'}
                  </button>
                  <button
                    type="button"
                    className="outline danger"
                    disabled={disabled}
                    onClick={() => {
                      if (
                        confirm(
                          'Supprimer définitivement « ' +
                            r.title +
                            ' »? Les points collectifs associés seront retirés.'
                        )
                      )
                        void run(async () => {
                          await rpc('admin_delete_bonus_definition', {
                            p_challenge: edition.id,
                            p_id: r.id,
                            p_kind: 'collective'
                          })
                          if (form.id === r.id) setForm(initial(edition))
                        })
                    }}
                  >
                    Supprimer
                  </button>
                </div>
              </article>
            )
          })}
        </>
      )}
    </>
  )
}
