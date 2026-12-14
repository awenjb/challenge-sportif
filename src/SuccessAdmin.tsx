import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useRef, useState } from 'react'
import { db } from './supabase'
import { Medal, MedalPicker } from './SuccessMedal'
import { orderSports } from './sports-order.mjs'

type Edition = {
  id: string
  starts_on: string
  ends_on: string
  status: string
  archived?: boolean
}
type Sport = { id: string; label: string; unit: string }
type Criterion =
  | 'first_activity'
  | 'activity'
  | 'activity_count'
  | 'diversity'
  | 'weekly_days'
  | 'streak'
  | 'sport_points'
  | 'bonus_count'
  | 'quota_count'
  | 'success_count'
  | 'team_size'
  | 'single_activity'
  | 'specific_sports'
type SuccessRule = {
  id: string | null
  title: string
  description: string
  scope: 'personal' | 'team'
  criterion: Criterion
  rule_id: string | null
  required_rule_ids: string[]
  threshold: number
  starts_on: string
  ends_on: string
  weekdays: number[]
  frequency: 'once' | 'daily' | 'weekly'
  icon: string
  enabled: boolean
  sort_order?: number
}
const criteria: Record<Criterion, string> = {
  first_activity: 'Première activité',
  activity: 'Quantité d’activité',
  activity_count: 'Nombre d’activités',
  diversity: 'Pro des activités',
  weekly_days: 'Jours actifs dans la semaine',
  streak: 'Jours actifs consécutifs',
  sport_points: 'Points sportifs',
  bonus_count: 'Pro des bonus',
  quota_count: 'Pro des quotas',
  success_count: 'Pro des succès',
  team_size: 'Nombre de membres dans l’équipe',
  single_activity: 'Quantité sur une seule activité',
  specific_sports: 'Combinaison de sports spécifiques'
}
const days = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.']
const initial = (e: Edition): SuccessRule => ({
  id: null,
  title: '',
  description: '',
  scope: 'personal',
  criterion: 'first_activity',
  rule_id: null,
  required_rule_ids: [],
  threshold: 1,
  starts_on: e.starts_on,
  ends_on: e.ends_on,
  weekdays: [1, 2, 3, 4, 5, 6, 7],
  frequency: 'once',
  icon: 'trophy:neutral',
  enabled: true
})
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
export default function SuccessAdmin({
  edition,
  onChange
}: {
  edition: Edition
  onChange: () => Promise<void>
}) {
  const [rows, setRows] = useState<SuccessRule[]>([])
  const [sports, setSports] = useState<Sport[]>([])
  const [form, setForm] = useState(initial(edition))
  const [loading, setLoading] = useState(true)
  const [loaded, setLoaded] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const [rev, setRev] = useState(0)
  const editor = useRef<HTMLDetailsElement>(null)
  const locked = !!edition.archived || edition.status === 'closed',
    disabled = locked || busy || loading || !loaded
  const change = <K extends keyof SuccessRule>(key: K, value: SuccessRule[K]) =>
    setForm((old) => ({ ...old, [key]: value }))
  useEffect(() => {
    let live = true
    setLoading(true)
    setError('')
    void (async () => {
      try {
        if (!db) throw Error('Supabase non configuré')
        const [r, s] = await Promise.all([
          rpc<SuccessRule[]>('admin_successes', { p_challenge: edition.id }),
          db
            .from('rules')
            .select('id,label,unit')
            .eq('challenge_id', edition.id)
            .order('sort_order')
        ])
        if (s.error) throw s.error
        if (live) {
          setRows(r)
          setSports(orderSports(s.data as Sport[]))
          setLoaded(true)
        }
      } catch (e) {
        if (live) {
          setError(err(e))
          setLoaded(false)
        }
      } finally {
        if (live) setLoading(false)
      }
    })()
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
      setMessage('C’est enregistré!')
      setLoading(true)
      setRev((v) => v + 1)
      try {
        await onChange()
      } catch (e) {
        setError('Enregistré, mais actualisation incomplète : ' + err(e))
      }
    } catch (e) {
      setError(err(e))
    } finally {
      setBusy(false)
    }
  }
  const hasSport = ['first_activity', 'activity', 'activity_count', 'single_activity'].includes(
      form.criterion
    ),
    sport = sports.find((s) => s.id === form.rule_id)
  const multi = form.criterion === 'specific_sports',
    single = form.criterion === 'single_activity'
  const validCriteria =
    (!single || !!sport) &&
    (!multi ||
      (form.required_rule_ids.length >= 2 &&
        form.required_rule_ids.every((id) => sports.some((s) => s.id === id))))
  const decimal =
    single || form.criterion === 'sport_points' || (form.criterion === 'activity' && !!sport)
  const thresholdLabel = single
    ? 'Quantité minimale (' + (sport?.unit ?? 'unité') + ')'
    : form.criterion === 'team_size'
      ? 'Nombre minimum de membres'
      : form.criterion === 'activity'
        ? sport
          ? 'Quantité minimale (' + sport.unit + ')'
          : 'Nombre d’activités minimum'
        : form.criterion === 'diversity'
          ? 'Nombre de sports différents'
          : form.criterion === 'bonus_count'
            ? 'Nombre de bonus'
            : form.criterion === 'quota_count'
              ? 'Nombre de quotas'
              : form.criterion === 'success_count'
                ? 'Nombre de succès différents'
                : form.criterion === 'sport_points'
                  ? 'Points sportifs minimum'
                  : form.criterion === 'weekly_days' || form.criterion === 'streak'
                    ? 'Nombre de jours'
                    : 'Nombre d’activités'
  const details = (r: SuccessRule) =>
    [
      criteria[r.criterion],
      r.rule_id ? sports.find((s) => s.id === r.rule_id)?.label : '',
      r.criterion === 'specific_sports'
        ? (r.required_rule_ids ?? [])
            .map((id) => sports.find((s) => s.id === id)?.label)
            .filter(Boolean)
            .join(', ')
        : r.criterion !== 'first_activity'
          ? 'Seuil : ' + r.threshold
          : '',
      r.criterion === 'team_size'
        ? 'Taille de l’équipe'
        : r.scope === 'team'
          ? 'Chaque membre de l’équipe'
          : 'Individuel',
      r.frequency === 'once'
        ? 'Une fois sur la période'
        : r.frequency === 'daily'
          ? 'Une fois par jour'
          : 'Une fois par semaine'
    ]
      .filter(Boolean)
      .join(' · ')
  return (
    <div className="bonus-management">
      <h3>Succès de l’événement</h3>
      <p>
        Les succès ne rapportent pas de points. Ils tiennent compte des activités et bonus déjà
        obtenus.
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
        <p role="status">Chargement…</p>
      ) : !loaded ? (
        <button type="button" className="outline" onClick={() => setRev((v) => v + 1)}>
          Réessayer
        </button>
      ) : (
        <>
          <details ref={editor} className="bonus-create">
            <summary>{form.id ? 'Modifier le succès' : 'Créer un succès'}</summary>
            <form
              className="admin-block"
              onSubmit={(e) => {
                e.preventDefault()
                if (
                  disabled ||
                  !validCriteria ||
                  !form.weekdays.length ||
                  !confirm('Enregistrer ce succès? Les résultats existants seront recalculés.')
                )
                  return
                void run(async () => {
                  await rpc('admin_save_success_v2', {
                    p_challenge: edition.id,
                    p_id: form.id,
                    p_title: form.title,
                    p_description: form.description,
                    p_scope: form.scope,
                    p_criterion: form.criterion,
                    p_rule: hasSport ? form.rule_id : null,
                    p_threshold: multi
                      ? form.required_rule_ids.length
                      : form.criterion === 'first_activity'
                        ? 1
                        : form.threshold,
                    p_required_rules: multi ? form.required_rule_ids : [],
                    p_start: form.starts_on,
                    p_end: form.ends_on,
                    p_weekdays: form.weekdays,
                    p_frequency: form.frequency,
                    p_icon: form.icon
                  })
                  setForm(initial(edition))
                })
              }}
            >
              <label>
                Nom du succès
                <input
                  required
                  maxLength={100}
                  value={form.title}
                  disabled={disabled}
                  onChange={(e) => change('title', e.target.value)}
                />
              </label>
              <label>
                Description
                <textarea
                  maxLength={2000}
                  value={form.description}
                  disabled={disabled}
                  onChange={(e) => change('description', e.target.value)}
                />
              </label>
              <label>
                Type de succès
                <select
                  value={form.scope}
                  disabled={disabled}
                  onChange={(e) =>
                    setForm((old) => ({
                      ...old,
                      scope: e.target.value as SuccessRule['scope'],
                      ...(e.target.value === 'personal' && old.criterion === 'team_size'
                        ? {
                            criterion: 'first_activity' as const,
                            rule_id: null,
                            required_rule_ids: [],
                            threshold: 1,
                            frequency: 'once' as const
                          }
                        : {})
                    }))
                  }
                >
                  <option value="personal">Succès personnel</option>
                  <option value="team">Succès d’équipe</option>
                </select>
              </label>
              <MedalPicker
                value={form.icon}
                onChange={(v) => change('icon', v)}
                disabled={disabled}
              />
              {form.scope === 'team' && form.criterion !== 'team_size' && (
                <p className="sub">
                  Tous les membres actuels (au moins deux) doivent remplir le critère dans la même
                  période. Les changements d’équipe peuvent modifier les succès attribués.
                </p>
              )}
              <label>
                Critère
                <select
                  value={form.criterion}
                  disabled={disabled}
                  onChange={(e) =>
                    setForm((old) => ({
                      ...old,
                      criterion: e.target.value as Criterion,
                      rule_id: null,
                      required_rule_ids: [],
                      threshold: e.target.value === 'first_activity' ? 1 : 3,
                      frequency: 'once'
                    }))
                  }
                >
                  {Object.entries(criteria)
                    .filter(([k]) => k !== 'team_size' || form.scope === 'team')
                    .map(([k, v]) => (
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
                    <option value="">{single ? 'Choisir un sport' : 'Tous les sports'}</option>
                    {sports.map((s) => (
                      <option key={s.id} value={s.id}>
                        {s.label}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              {multi && (
                <fieldset className="group-field">
                  <legend>Sports requis (au moins deux)</legend>
                  <div className="group-peers">
                    {sports.map((s) => (
                      <label className="check-label" key={s.id}>
                        <input
                          type="checkbox"
                          checked={form.required_rule_ids.includes(s.id)}
                          disabled={disabled}
                          onChange={(e) =>
                            setForm((old) => ({
                              ...old,
                              required_rule_ids: e.target.checked
                                ? [...old.required_rule_ids, s.id]
                                : old.required_rule_ids.filter((id) => id !== s.id)
                            }))
                          }
                        />
                        {s.label}
                      </label>
                    ))}
                  </div>
                  <p className="sub">
                    Au moins une activité de chaque sport doit être déclarée dans la même période.
                  </p>
                </fieldset>
              )}
              {form.criterion !== 'first_activity' && !multi && (
                <label>
                  {thresholdLabel}
                  <input
                    type="number"
                    required
                    min={form.criterion === 'team_size' ? 2 : decimal ? 0.01 : 1}
                    max={
                      form.criterion === 'weekly_days'
                        ? 7
                        : form.criterion === 'streak'
                          ? 366
                          : 1000000
                    }
                    step={decimal ? 'any' : 1}
                    value={form.threshold || ''}
                    disabled={disabled}
                    onChange={(e) => change('threshold', Number(e.target.value))}
                  />
                </label>
              )}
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
                <legend>Jours pris en compte</legend>
                <div className="group-peers">
                  {days.map((day, i) => (
                    <label className="check-label" key={day}>
                      <input
                        type="checkbox"
                        checked={form.weekdays.includes(i + 1)}
                        disabled={disabled}
                        onChange={(e) =>
                          change(
                            'weekdays',
                            e.target.checked
                              ? [...form.weekdays, i + 1].sort((a, b) => a - b)
                              : form.weekdays.filter((x) => x !== i + 1)
                          )
                        }
                      />
                      {day}
                    </label>
                  ))}
                </div>
              </fieldset>
              <label>
                Fréquence
                <select
                  value={form.frequency}
                  disabled={disabled}
                  onChange={(e) => change('frequency', e.target.value as SuccessRule['frequency'])}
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
              {form.criterion === 'team_size' && (
                <p className="sub">
                  Attribué à tous les membres de l’équipe dès que sa taille atteint le seuil pendant
                  la période admissible. Aucune activité nécessaire.
                </p>
              )}
              {form.criterion === 'success_count' && (
                <p className="sub">
                  Chaque succès différent obtenu pendant la période compte une fois (personnel ou
                  d’équipe). Les succès de type Pro des succès ne comptent pas, même avec des seuils
                  différents.
                </p>
              )}
              {form.criterion === 'weekly_days' && (
                <p className="sub">
                  Le seuil doit être atteint dans une même semaine (lundi à dimanche).
                </p>
              )}
              {form.criterion === 'quota_count' && (
                <p className="sub">
                  Un quota atteint par sport et par semaine, selon les barèmes existants.
                </p>
              )}
              <div className="admin-actions">
                <button disabled={disabled || !validCriteria || !form.weekdays.length}>
                  {form.id ? 'Enregistrer' : 'Créer le succès'}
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
          <h3>Succès créés ({rows.length})</h3>
          {!rows.length ? (
            <p>Aucun succès créé.</p>
          ) : (
            <p className="sub">
              Ordre d’affichage dans les profils. Les nouveaux succès sont ajoutés à la fin.
            </p>
          )}
          {rows.map((r, index) => (
            <article className="admin-block" key={r.id}>
              <div className="success-order-heading">
                <h3 className="success-admin-title">
                  <span className="success-order-number">{index + 1}.</span>
                  <Medal icon={r.icon} earned={r.enabled} size={42} /> {r.title}
                </h3>
                <div
                  className="success-order-actions"
                  role="group"
                  aria-label={'Déplacer ' + r.title}
                >
                  <button
                    type="button"
                    className="outline"
                    title="Monter"
                    aria-label={'Monter ' + r.title}
                    disabled={disabled || index === 0}
                    onClick={() =>
                      void run(() =>
                        rpc('admin_move_success', {
                          p_challenge: edition.id,
                          p_id: r.id,
                          p_direction: -1
                        })
                      )
                    }
                  >
                    ↑
                  </button>
                  <button
                    type="button"
                    className="outline"
                    title="Descendre"
                    aria-label={'Descendre ' + r.title}
                    disabled={disabled || index === rows.length - 1}
                    onClick={() =>
                      void run(() =>
                        rpc('admin_move_success', {
                          p_challenge: edition.id,
                          p_id: r.id,
                          p_direction: 1
                        })
                      )
                    }
                  >
                    ↓
                  </button>
                </div>
              </div>
              <p>{details(r)}</p>
              <p>
                {formatDateRange(r.starts_on, r.ends_on)} ·{' '}
                {r.weekdays.map((d) => days[d - 1]).join(', ')} ·{' '}
                {r.enabled ? 'Activé' : 'Désactivé'}
              </p>
              {r.description && <p>{r.description}</p>}
              <div className="admin-actions">
                <button
                  type="button"
                  className="outline"
                  disabled={disabled}
                  onClick={() => {
                    setForm({ ...r, required_rule_ids: r.required_rule_ids ?? [] })
                    if (editor.current) {
                      editor.current.open = true
                      editor.current.scrollIntoView({ block: 'start', behavior: 'smooth' })
                      editor.current.querySelector('input')?.focus({ preventScroll: true })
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
                          ? 'Désactiver ce succès et retirer les distinctions correspondantes?'
                          : 'Réactiver ce succès?'
                      )
                    )
                      void run(() =>
                        rpc('admin_set_success_enabled', {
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
                        'Supprimer définitivement « ' +
                          r.title +
                          ' » et les distinctions correspondantes? Les points et activités resteront inchangés.'
                      )
                    )
                      void run(async () => {
                        await rpc('admin_delete_success', { p_challenge: edition.id, p_id: r.id })
                        if (form.id === r.id) setForm(initial(edition))
                      })
                  }}
                >
                  Supprimer
                </button>
              </div>
            </article>
          ))}
        </>
      )}
    </div>
  )
}
