import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useRef, useState } from 'react'
import { db } from './supabase'
import { orderSports } from './sports-order.mjs'
import { FeatureToggle } from './BonusFeatureToggle'
import type { AutomaticBonusRule, BonusCriterion } from './automatic-bonus.mjs'
type Edition = {
  id: string
  starts_on: string
  ends_on: string
  status: string
  archived?: boolean
}
type Sport = { id: string; label: string; unit: string }
const days = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche']
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
export function progressConditions(
  criterion: BonusCriterion | undefined,
  threshold: number | undefined,
  frequency: string
) {
  const n = Number(threshold ?? 1)
  const repeat =
    frequency === 'once'
      ? 'Une fois sur la période'
      : criterion === 'streak'
        ? 'Chaque nouvelle série complète'
        : 'Une fois par semaine'
  if (criterion === 'weekly_diversity') return n + ' sports différents dans une semaine · ' + repeat
  if (criterion === 'daily_diversity') return n + ' sports différents le même jour · ' + repeat
  if (criterion === 'event_diversity') return n + ' sports différents pendant la période'
  if (criterion === 'weekly_points') return fmt(n) + ' pts sportifs dans une semaine · ' + repeat
  if (criterion === 'weekly_quotas' || criterion === 'half_quotas')
    return (
      n +
      ' quotas sportifs à ' +
      (criterion === 'half_quotas' ? '50 %' : '100 %') +
      ' dans une semaine · ' +
      repeat
    )
  if (criterion === 'selected_count')
    return n + ' activités parmi les sports sélectionnés · ' + repeat
  if (criterion === 'weekly_days') return n + ' jours actifs distincts dans une semaine · ' + repeat
  if (criterion === 'streak') return n + ' jours actifs consécutifs · ' + repeat
  if (criterion === 'team_points')
    return (
      fmt(n) +
      ' pts sportifs par semaine pour chaque membre de l’équipe (au moins 2 membres) · ' +
      repeat
    )
  return null
}
export function bonusConditions(
  r: AutomaticBonusRule,
  sports: { id: string; label: string }[] = []
) {
  const progress = progressConditions(r.criterion, r.threshold, r.frequency)
  if (progress) {
    const labels =
      r.criterion === 'selected_count'
        ? (r.selected_rule_ids ?? [])
            .map((id) => sports.find((s) => s.id === id)?.label)
            .filter(Boolean)
        : []
    return progress + (labels.length ? ' · ' + labels.join(', ') : '')
  }
  return (
    (r.sport ?? 'Tous les sports') +
    (r.rule_id && Number(r.min_quantity) > 0
      ? ' · minimum ' + fmt(r.min_quantity) + ' ' + r.unit + ' par jour'
      : '') +
    ' · ' +
    (r.weekdays.length === 7
      ? 'Tous les jours'
      : days.filter((_, i) => r.weekdays.includes(i + 1)).join(', ')) +
    ' · ' +
    (r.frequency === 'daily'
      ? r.weekdays.length === 1
        ? 'Une fois par semaine'
        : 'Une fois par jour'
      : 'Une fois sur la période')
  )
}
async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  if (!db) throw Error('Supabase non configuré')
  const { data, error } = await db.rpc(name, args)
  if (error) throw error
  return data as T
}
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
export default function AutomaticBonusAdmin({
  edition,
  sports,
  onChange
}: {
  edition: Edition
  sports: Sport[]
  onChange: () => Promise<void>
}) {
  const [rows, setRows] = useState<AutomaticBonusRule[]>([])
  const [title, setTitle] = useState('')
  const [sport, setSport] = useState('')
  const [minimum, setMinimum] = useState('0')
  const [points, setPoints] = useState('10')
  const [start, setStart] = useState(edition.starts_on)
  const [end, setEnd] = useState(edition.ends_on)
  const [weekdays, setWeekdays] = useState([1, 2, 3, 4, 5, 6, 7])
  const [frequency, setFrequency] = useState<'once' | 'daily'>('once')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const [revision, setRevision] = useState(0)
  const [criterion, setCriterion] = useState<BonusCriterion>('activity')
  const [threshold, setThreshold] = useState('3')
  const [showProgress, setShowProgress] = useState(false)
  const [selectedRules, setSelectedRules] = useState<string[]>([])
  const [editing, setEditing] = useState('')
  const editor = useRef<HTMLDetailsElement>(null)
  const reset = () => {
    setEditing('')
    setTitle('')
    setSport('')
    setMinimum('0')
    setPoints('10')
    setStart(edition.starts_on)
    setEnd(edition.ends_on)
    setWeekdays([1, 2, 3, 4, 5, 6, 7])
    setFrequency('once')
    setCriterion('activity')
    setThreshold('3')
    setShowProgress(false)
    setSelectedRules([])
  }
  const locked = edition.archived || edition.status === 'closed',
    selected = sports.find((s) => s.id === sport)
  const extended = [
    'weekly_diversity',
    'daily_diversity',
    'event_diversity',
    'weekly_points',
    'weekly_quotas',
    'half_quotas',
    'selected_count'
  ].includes(criterion)
  const [loadingRows, setLoadingRows] = useState(true)
  useEffect(() => {
    let live = true
    setLoadingRows(true)
    rpc<AutomaticBonusRule[]>('admin_automatic_bonus_list', { p_challenge: edition.id })
      .then((x) => {
        if (live) setRows(x)
      })
      .catch((e) => {
        if (live) setError(err(e))
      })
      .finally(() => {
        if (live) setLoadingRows(false)
      })
    return () => {
      live = false
    }
  }, [edition.id, revision])
  async function run(action: () => Promise<unknown>) {
    if (busy || locked || loadingRows) return
    setBusy(true)
    setError('')
    setMessage('')
    try {
      await action()
      setLoadingRows(true)
      setRevision((v) => v + 1)
      setMessage('Modification enregistrée.')
      try {
        await onChange()
      } catch (e) {
        setError('Modification enregistrée, mais actualisation incomplète : ' + err(e))
      }
    } catch (e) {
      setError(err(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <>
      <h3>Bonus automatiques</h3>
      <p>
        Attribués automatiquement selon les activités ou les objectifs de régularité et d’équipe.
        Les activités déjà saisies sur les dates admissibles sont prises en compte.
      </p>
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
      {message && (
        <p className="notice" role="status">
          {message}
        </p>
      )}
      <details ref={editor} className="bonus-create">
        <summary>
          {editing ? 'Modifier le bonus automatique' : 'Créer un bonus automatique'}
        </summary>
        <form
          className="admin-block"
          onSubmit={(e) => {
            e.preventDefault()
            if (busy || locked || loadingRows) return
            if (
              (criterion === 'activity' && !weekdays.length) ||
              (criterion === 'selected_count' && !selectedRules.length) ||
              !confirm(
                (editing ? 'Modifier' : 'Créer') +
                  ' ce bonus? Les points seront recalculés sur toute la période.'
              )
            )
              return
            void run(async () => {
              if (editing)
                await rpc('admin_edit_automatic_bonus', {
                  p_challenge: edition.id,
                  p_id: editing,
                  p_title: title,
                  p_criterion: criterion,
                  p_rule: criterion === 'activity' ? sport || null : null,
                  p_min_quantity: criterion === 'activity' && sport ? Number(minimum) : 0,
                  p_threshold: criterion === 'activity' ? 1 : Number(threshold),
                  p_points: Number(points),
                  p_start: start,
                  p_end: end,
                  p_weekdays: criterion === 'activity' ? weekdays : [1, 2, 3, 4, 5, 6, 7],
                  p_frequency: criterion === 'event_diversity' ? 'once' : frequency,
                  p_selected_rules: criterion === 'selected_count' ? selectedRules : [],
                  p_show_team_progress: criterion === 'team_points' && showProgress,
                  p_show_profile_progress: criterion === 'streak' && showProgress
                })
              else if (criterion === 'activity')
                await rpc('admin_create_automatic_bonus', {
                  p_challenge: edition.id,
                  p_title: title,
                  p_rule: sport || null,
                  p_min_quantity: sport ? Number(minimum) : 0,
                  p_points: Number(points),
                  p_start: start,
                  p_end: end,
                  p_weekdays: weekdays,
                  p_frequency: frequency
                })
              else if (extended)
                await rpc('admin_create_extended_bonus', {
                  p_challenge: edition.id,
                  p_title: title,
                  p_criterion: criterion,
                  p_threshold: Number(threshold),
                  p_points: Number(points),
                  p_start: start,
                  p_end: end,
                  p_frequency: criterion === 'event_diversity' ? 'once' : frequency,
                  p_selected_rules: criterion === 'selected_count' ? selectedRules : []
                })
              else
                await rpc('admin_create_progress_bonus', {
                  p_challenge: edition.id,
                  p_title: title,
                  p_criterion: criterion,
                  p_threshold: Number(threshold),
                  p_points: Number(points),
                  p_start: start,
                  p_end: end,
                  p_frequency: frequency,
                  p_show_team_progress: criterion === 'team_points' && showProgress,
                  p_show_profile_progress: criterion === 'streak' && showProgress
                })
              reset()
            })
          }}
        >
          <label>
            Nom du bonus
            <input
              required
              maxLength={100}
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              disabled={locked}
            />
          </label>
          <label>
            Type de bonus
            <select
              value={criterion}
              disabled={locked}
              onChange={(e) => {
                setCriterion(e.target.value as BonusCriterion)
                setThreshold(
                  ['team_points', 'weekly_points'].includes(e.target.value) ? '100' : '3'
                )
                setFrequency('once')
                setShowProgress(false)
                setSelectedRules([])
              }}
            >
              <option value="activity">Activité / quantité par jour</option>
              <option value="weekly_days">Nombre de jours actifs par semaine</option>
              <option value="streak">Jours actifs consécutifs</option>
              <option value="team_points">Points sportifs de chaque membre de l’équipe</option>
              <option value="weekly_diversity">Sports différents dans la semaine</option>
              <option value="daily_diversity">Sports différents le même jour</option>
              <option value="event_diversity">Sports différents sur la période</option>
              <option value="weekly_points">Points sportifs personnels par semaine</option>
              <option value="weekly_quotas">Quotas complets par semaine</option>
              <option value="half_quotas">Demi-quotas par semaine</option>
              <option value="selected_count">Nombre d’activités de sports choisis</option>
            </select>
          </label>
          <div className="fields">
            {criterion === 'activity' ? (
              <>
                <label>
                  Sport
                  <select
                    value={sport}
                    disabled={locked}
                    onChange={(e) => {
                      setSport(e.target.value)
                      setMinimum('0')
                    }}
                  >
                    <option value="">Tous les sports</option>
                    {orderSports(sports).map((s) => (
                      <option value={s.id} key={s.id}>
                        {s.label}
                      </option>
                    ))}
                  </select>
                </label>
                {selected && (
                  <label>
                    Quantité minimale par jour ({selected.unit})
                    <input
                      required
                      type="number"
                      min="0"
                      max="1000000"
                      step="any"
                      value={minimum}
                      onChange={(e) => setMinimum(e.target.value)}
                      disabled={locked}
                    />
                  </label>
                )}
              </>
            ) : (
              <label>
                {criterion === 'team_points'
                  ? 'Points sportifs minimum par membre et par semaine'
                  : criterion === 'weekly_points'
                    ? 'Points sportifs minimum'
                    : extended
                      ? 'Seuil'
                      : 'Nombre de jours actifs'}
                <input
                  required
                  type="number"
                  min={['team_points', 'weekly_points'].includes(criterion) ? 0.01 : 1}
                  max={criterion === 'weekly_days' ? 7 : criterion === 'streak' ? 366 : 1000000}
                  step={['team_points', 'weekly_points'].includes(criterion) ? 0.01 : 1}
                  value={threshold}
                  onChange={(e) => setThreshold(e.target.value)}
                  disabled={locked}
                />
              </label>
            )}
            <label>
              Points du bonus
              <input
                required
                type="number"
                min="0.01"
                max="1000"
                step="0.01"
                value={points}
                onChange={(e) => setPoints(e.target.value)}
                disabled={locked}
              />
            </label>
          </div>
          <div className="fields">
            <label>
              Du (inclus)
              <input
                required
                type="date"
                min={edition.starts_on}
                max={edition.ends_on}
                value={start}
                onChange={(e) => setStart(e.target.value)}
                disabled={locked}
              />
            </label>
            <label>
              Au (inclus)
              <input
                required
                type="date"
                min={start}
                max={edition.ends_on}
                value={end}
                onChange={(e) => setEnd(e.target.value)}
                disabled={locked}
              />
            </label>
          </div>
          {criterion === 'activity' && (
            <fieldset className="group-field">
              <legend>Jours admissibles</legend>
              <div className="group-peers">
                {days.map((d, i) => (
                  <label key={d} className="check-label">
                    <input
                      type="checkbox"
                      checked={weekdays.includes(i + 1)}
                      disabled={locked}
                      onChange={(e) =>
                        setWeekdays((old) =>
                          e.target.checked
                            ? [...old, i + 1].sort((a, b) => a - b)
                            : old.filter((x) => x !== i + 1)
                        )
                      }
                    />
                    {d}
                  </label>
                ))}
              </div>
              <div className="admin-actions">
                <button
                  type="button"
                  className="outline"
                  disabled={locked}
                  onClick={() => setWeekdays([1, 2, 3, 4, 5, 6, 7])}
                >
                  Tous les jours
                </button>
                <button
                  type="button"
                  className="outline"
                  disabled={locked}
                  onClick={() => setWeekdays([6, 7])}
                >
                  Week-end
                </button>
              </div>
            </fieldset>
          )}
          {criterion === 'selected_count' && (
            <fieldset className="group-field">
              <legend>Sports admissibles</legend>
              <div className="group-peers">
                {orderSports(sports).map((s) => (
                  <label className="check-label" key={s.id}>
                    <input
                      type="checkbox"
                      checked={selectedRules.includes(s.id)}
                      disabled={locked}
                      onChange={(e) =>
                        setSelectedRules((old) =>
                          e.target.checked ? [...old, s.id] : old.filter((id) => id !== s.id)
                        )
                      }
                    />
                    {s.label}
                  </label>
                ))}
              </div>
            </fieldset>
          )}
          <label>
            Fréquence
            <select
              value={frequency}
              onChange={(e) => setFrequency(e.target.value as 'once' | 'daily')}
              disabled={locked}
            >
              <option value="once">Une fois sur toute la période</option>
              {criterion !== 'event_diversity' && (
                <option value="daily">
                  {criterion === 'activity'
                    ? 'Une fois par jour admissible'
                    : criterion === 'streak'
                      ? 'Chaque série complète (sans chevauchement)'
                      : 'Une fois par semaine'}
                </option>
              )}
            </select>
          </label>
          {criterion === 'team_points' && (
            <>
              <p className="sub">
                Tous les membres actuels de l’équipe (au moins deux) doivent atteindre le seuil,
                sans compter les bonus. Les points sont attribués à chacun et recalculés si la
                composition de l’équipe change.
              </p>
              <label className="check-label bonus-feature-toggle">
                <input
                  type="checkbox"
                  checked={showProgress}
                  disabled={locked || busy || loadingRows}
                  onChange={(e) => setShowProgress(e.target.checked)}
                />
                Afficher la progression dans l’onglet Équipe
              </label>
            </>
          )}
          {criterion === 'streak' && (
            <label className="check-label bonus-feature-toggle">
              <input
                type="checkbox"
                checked={showProgress}
                disabled={locked || busy || loadingRows}
                onChange={(e) => setShowProgress(e.target.checked)}
              />
              Afficher la progression dans le profil
            </label>
          )}
          <button
            disabled={
              busy ||
              locked ||
              loadingRows ||
              (criterion === 'activity' && !weekdays.length) ||
              (criterion === 'selected_count' && !selectedRules.length)
            }
          >
            {editing ? 'Enregistrer' : 'Créer le bonus automatique'}
          </button>
          {editing && (
            <button type="button" className="outline" disabled={busy} onClick={reset}>
              Annuler
            </button>
          )}
        </form>
      </details>
      <h3>Bonus automatiques créés ({rows.length})</h3>
      {loadingRows ? (
        <p className="sub">Actualisation des bonus…</p>
      ) : (
        !rows.length && <p>Aucun bonus automatique créé.</p>
      )}
      {rows.map((r) => (
        <article key={r.id} className="admin-block">
          <h3>
            {r.title} · +{fmt(r.points)} pts
          </h3>
          <p>
            {formatDateRange(r.starts_on, r.ends_on)} · {r.enabled ? 'Activé' : 'Désactivé'}
          </p>
          <p>{bonusConditions(r, sports)}</p>
          <FeatureToggle
            checked={!!r.featured}
            disabled={locked || busy || loadingRows}
            onChange={(value) =>
              void run(() =>
                rpc('admin_set_bonus_featured', {
                  p_challenge: edition.id,
                  p_kind: 'automatic',
                  p_id: r.id,
                  p_featured: value
                })
              )
            }
          />
          {r.criterion === 'team_points' && (
            <label className="check-label bonus-feature-toggle">
              <input
                type="checkbox"
                checked={!!r.show_team_progress}
                disabled={locked || busy || loadingRows}
                onChange={(e) => {
                  const value = e.target.checked
                  void run(() =>
                    rpc('admin_set_team_bonus_progress', {
                      p_challenge: edition.id,
                      p_bonus: r.id,
                      p_visible: value
                    })
                  )
                }}
              />
              Afficher la progression dans l’onglet Équipe
            </label>
          )}
          {r.criterion === 'streak' && (
            <label className="check-label bonus-feature-toggle">
              <input
                type="checkbox"
                checked={!!r.show_profile_progress}
                disabled={locked || busy || loadingRows}
                onChange={(e) => {
                  const value = e.target.checked
                  void run(() =>
                    rpc('admin_set_profile_bonus_progress', {
                      p_challenge: edition.id,
                      p_bonus: r.id,
                      p_visible: value
                    })
                  )
                }}
              />
              Afficher la progression dans le profil
            </label>
          )}
          <div className="admin-actions">
            <button
              type="button"
              className="outline"
              disabled={locked || busy || loadingRows}
              onClick={() => {
                setEditing(r.id)
                setTitle(r.title)
                setSport(r.rule_id ?? '')
                setMinimum(String(r.min_quantity))
                setPoints(String(r.points))
                setStart(r.starts_on)
                setEnd(r.ends_on)
                setWeekdays(r.weekdays)
                setFrequency(r.frequency)
                setCriterion(r.criterion ?? 'activity')
                setThreshold(String(r.threshold ?? 1))
                setShowProgress(!!(r.show_team_progress || r.show_profile_progress))
                setSelectedRules(r.selected_rule_ids ?? [])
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
              className="outline danger"
              disabled={locked || busy || loadingRows}
              onClick={() => {
                if (
                  confirm(
                    'Supprimer définitivement « ' +
                      r.title +
                      ' »? Tous les points associés seront retirés et les scores recalculés.'
                  )
                )
                  void run(async () => {
                    await rpc('admin_delete_bonus_definition', {
                      p_challenge: edition.id,
                      p_id: r.id,
                      p_kind: 'automatic'
                    })
                    if (editing === r.id) reset()
                  })
              }}
            >
              Supprimer
            </button>
            <button
              className={r.enabled ? 'outline' : 'reward-reactivate'}
              disabled={locked || busy || loadingRows}
              onClick={() => {
                if (
                  confirm(
                    r.enabled
                      ? 'Désactiver ce bonus? Tous les points de ce bonus seront retirés.'
                      : 'Réactiver ce bonus et recalculer les scores?'
                  )
                )
                  void run(() =>
                    rpc('admin_set_automatic_bonus_enabled', {
                      p_bonus: r.id,
                      p_enabled: !r.enabled
                    })
                  )
              }}
            >
              {r.enabled ? 'Désactiver' : 'Réactiver'}
            </button>
          </div>
        </article>
      ))}
    </>
  )
}
