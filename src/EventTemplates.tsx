// Création d’une édition en brouillon à partir de modèles ; configuration de son identité visuelle.
import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
import { Medal, MedalPicker } from './SuccessMedal'
import { Glyph } from './ui'
import type { EventCard } from './EventPortal'
import { eventStyles } from './EventDesign'
type Template = {
  id: string
  name: string
  description: string
  theme: string
  style?: string
  motto: string
  emblem: string
  sport_count: number
  defaults?: Defaults
  duration?: number
  updated_at?: string
}
type Defaults = {
  visual_theme?: string
  visual_style?: string
  motto?: string
  emblem?: string
  description?: string
  max_team_size?: number | null
  team_scoring?: string
  access_mode?: 'public' | 'private'
  listed?: boolean
  outsider_preview?: boolean
  registration_open?: boolean
}
const builtins: Template[] = [
  {
    id: 'multisport',
    name: 'Challenge multisport',
    description:
      'Le modèle actuel : 34 sports, quotas hebdomadaires et 50 % du taux normal après le quota. Bonus et succès par défaut.',
    theme: 'original',
    motto: '',
    emblem: 'trophy:emerald',
    sport_count: 34
  },
  {
    id: 'endurance',
    name: 'Challenge endurance',
    description:
      '12 activités : endurance, plein air et préparation physique. Bonus liés à la régularité et aux quotas.',
    theme: 'boreal',
    motto: '',
    emblem: 'sport-bike:sapphire',
    sport_count: 12
  },
  {
    id: 'fitness',
    name: 'Challenge remise en forme',
    description:
      '16 activités accessibles, renforcement et mobilité. Bonus de régularité à partir de 4 jours actifs par semaine.',
    theme: 'volcano',
    motto: '',
    emblem: 'heart:ruby',
    sport_count: 16
  },
  {
    id: 'team',
    name: 'Challenge par équipe',
    description:
      '34 sports, classement par moyenne et équipes de 6 personnes maximum par défaut. Bonus de coopération renforcés.',
    theme: 'aurora',
    motto: '',
    emblem: 'team:amethyst',
    sport_count: 34,
    defaults: { max_team_size: 6, team_scoring: 'average' }
  },
  {
    id: 'discovery',
    name: 'Challenge découverte',
    description: '34 sports, récompenses supplémentaires pour la variété des activités.',
    theme: 'ocean',
    motto: '',
    emblem: 'compass:sapphire',
    sport_count: 34
  },
  {
    id: 'sports-club',
    name: 'Club sportif',
    description:
      'Une base multisport pour les membres d’un club. Personnalise les disciplines, barèmes et récompenses selon les besoins du club.',
    theme: 'ocean',
    motto: '',
    emblem: 'shield:sapphire',
    sport_count: 34
  },
  {
    id: 'classic',
    name: 'Challenge classique',
    description: '34 sports et quotas hebdomadaires, sans points au-delà du quota.',
    theme: 'eclipse',
    motto: '',
    emblem: 'trophy:gold',
    sport_count: 34
  },
  {
    id: 'blank',
    name: 'Challenge personnalisé',
    description:
      'Pars sans barèmes ni succès prédéfinis. Tous les outils de bonus restent disponibles.',
    theme: 'original',
    motto: '',
    emblem: 'trophy:neutral',
    sport_count: 0
  }
]
export const themes = [
  ['original', 'ZeChallenge (original)'],
  ['signature', 'Bleu et or'],
  ['halloween', 'Halloween'],
  ['christmas', 'Noël'],
  ['forest', 'Forêt'],
  ['ocean', 'Océan'],
  ['volcano', 'Volcan'],
  ['aurora', 'Aurore'],
  ['eclipse', 'Éclipse'],
  ['boreal', 'Boréal'],
  ['rowing', 'Aviron']
] as const
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
async function call<T>(
  name: string,
  args: Record<string, unknown> = {},
  signal?: AbortSignal
): Promise<T> {
  if (!db) throw Error('Supabase non configuré')
  const q = db.rpc(name, args),
    { data, error } = signal ? await readWithTimeout(q, 20000, signal) : await q
  if (error) throw error
  return data as T
}
function useTemplates(revision: number, enabled = true) {
  const [rows, setRows] = useState<Template[]>([])
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(true)
  useEffect(() => {
    if (!enabled) return
    const c = new AbortController()
    setLoading(true)
    setError('')
    void call<Template[]>('admin_event_templates', {}, c.signal)
      .then((data) => {
        if (!c.signal.aborted) setRows(data ?? [])
      })
      .catch((e) => {
        if (!c.signal.aborted) setError(err(e))
      })
      .finally(() => {
        if (!c.signal.aborted) setLoading(false)
      })
    return () => c.abort()
  }, [revision, enabled])
  return { rows, error, loading }
}
function ThemePicker({
  value,
  onChange,
  disabled = false
}: {
  value: string
  onChange: (v: string) => void
  disabled?: boolean
}) {
  return (
    <div className="event-theme-options" role="group" aria-label="Palette de couleurs">
      {themes.map(([id, label]) => (
        <button
          type="button"
          className={'event-theme-option outline' + (value === id ? ' selected' : '')}
          aria-pressed={value === id}
          disabled={disabled}
          key={id}
          onClick={() => onChange(id)}
        >
          <span className="event-theme-swatch" data-event-theme={id} />
          {label}
        </button>
      ))}
    </div>
  )
}
export function IdentityPreview({
  name,
  theme,
  motto,
  emblem,
  style
}: {
  name: string
  theme?: string
  motto?: string
  emblem?: string
  style?: string
}) {
  return (
    <div
      className="event-identity-preview"
      data-event-theme={theme ?? 'original'}
      data-event-style={style ?? 'standard'}
    >
      <Medal icon={emblem ?? 'trophy:neutral'} size={56} showTitle={false} />
      <h3>{name || 'Nom du challenge'}</h3>
      {motto && <p>{motto}</p>}
    </div>
  )
}

function StylePicker({
  value,
  onChange,
  disabled = false
}: {
  value: string
  onChange: (v: string) => void
  disabled?: boolean
}) {
  return (
    <div className="event-style-options" role="group" aria-label="Style de l’interface">
      {eventStyles.map(([id, label, description]) => (
        <button
          type="button"
          key={id}
          className={'outline event-style-option' + (value === id ? ' selected' : '')}
          aria-pressed={value === id}
          disabled={disabled}
          onClick={() => onChange(id)}
        >
          <span className="event-style-mini" data-event-style={id}>
            <i />
            <i />
            <i />
          </span>
          <strong>{label}</strong>
          <small>{description}</small>
        </button>
      ))}
    </div>
  )
}
function InterfacePreview({ theme, style }: { theme: string; style: string }) {
  return (
    <div
      className="event-design-preview event-theme-scope"
      data-event-theme={theme}
      data-event-style={style}
    >
      <small>Aperçu de l’interface · données fictives</small>
      <div className="event-preview-nav">
        <span>Accueil</span>
        <span>Activités</span>
        <span>Classements</span>
      </div>
      <div className="event-preview-metrics">
        <div className="event-preview-score">
          <small>{style === 'journal' ? 'Mes points' : 'POINTS CUMULÉS'}</small>
          <strong>
            1 245 <span>pts</span>
          </strong>
          <small>+35 aujourd’hui</small>
        </div>
        <div className="event-preview-rank">
          <small>{style === 'journal' ? 'Mon classement' : 'POSITION'}</small>
          <strong>03</strong>
          {style === 'chrono' && <small>↑ 1 place</small>}
        </div>
        <div className="event-preview-team">
          <small>{style === 'journal' ? 'Mon équipe' : 'MON ÉQUIPE'}</small>
          <strong>5 820 pts</strong>
        </div>
      </div>
      {style === 'chrono' && (
        <div className="chrono-gap-board">
          <div>
            <small>Écart devant</small>
            <strong>18 pts</strong>
          </div>
          <div>
            <small>Écart derrière</small>
            <strong>42 pts</strong>
          </div>
          <div>
            <small>Écart à la tête</small>
            <strong>235 pts</strong>
          </div>
        </div>
      )}
      {style === 'journal' && (
        <div className="journal-preview-note">
          <span aria-hidden="true">✦</span> Mon journal de séances
        </div>
      )}
      {theme === 'christmas' && (
        <div className="featured-event">
          <div className="featured-event-heading">
            <div>
              <small>À venir · Activité bonus</small>
              <h3>Le cadeau du 25</h3>
            </div>
            <strong>+25 pts</strong>
          </div>
          <small>25 décembre</small>
        </div>
      )}
      {theme === 'halloween' && (
        <div className="featured-event">
          <div className="featured-event-heading">
            <div>
              <small>À venir · Activité bonus</small>
              <h3>La chasse aux fantômes</h3>
            </div>
            <strong>+31 pts</strong>
          </div>
          <small>31 octobre</small>
        </div>
      )}
      {theme === 'rowing' && (
        <div className="featured-event">
          <div className="featured-event-heading">
            <div>
              <small>À venir · Activité bonus</small>
              <h3>Le défi des 2 000 m</h3>
            </div>
            <strong>+20 pts</strong>
          </div>
          <small>10 janvier</small>
        </div>
      )}
      <div className="event-preview-entry">
        <span>18 nov.</span>
        <strong>Aviron · 12 km</strong>
        <span>+8 pts</span>
      </div>
    </div>
  )
}
export function EventIdentityEditor({
  event,
  onSaved
}: {
  event: EventCard
  onSaved: () => Promise<void>
}) {
  const [theme, setTheme] = useState(event.visual_theme ?? 'original')
  const [style, setStyle] = useState(event.visual_style ?? 'standard')
  const [motto, setMotto] = useState(event.motto ?? '')
  const [busy, setBusy] = useState(false)
  const [error, E] = useState('')
  const [message, setMessage] = useState('')
  async function save() {
    setBusy(true)
    E('')
    setMessage('')
    try {
      await call('admin_set_event_identity', {
        p_challenge: event.id,
        p_theme: theme,
        p_style: style,
        p_motto: motto
      })
      await onSaved()
      setMessage('Identité enregistrée.')
    } catch (e) {
      E(err(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="event-access-editor">
      <h3>Identité visuelle</h3>
      <IdentityPreview
        name={event.name}
        theme={theme}
        style={style}
        motto={motto}
        emblem={event.emblem}
      />
      <h4>Style de l’interface</h4>
      <StylePicker value={style} onChange={setStyle} disabled={busy || event.archived} />
      <h4>Palette de couleurs</h4>
      <p className="sub">
        La palette choisie est conservée. Halloween (31 octobre) et Noël (24 et 25 décembre) sont
        appliqués automatiquement pendant ces journées, selon l’heure de Toronto. L’aperçu montre
        toujours la palette choisie.
      </p>
      <ThemePicker value={theme} onChange={setTheme} disabled={busy || event.archived} />
      <InterfacePreview theme={theme} style={style} />
      <label>
        Devise
        <input
          value={motto}
          maxLength={120}
          disabled={busy || event.archived}
          onChange={(e) => setMotto(e.target.value)}
        />
      </label>
      <button type="button" disabled={busy || event.archived} onClick={() => void save()}>
        Enregistrer l’identité
      </button>
      {error && <p role="alert">{error}</p>}
      {message && <p role="status">{message}</p>}
    </div>
  )
}
export function EventTemplateSave({ event }: { event: EventCard }) {
  const [name, setName] = useState(event.name)
  const [description, setDescription] = useState('')
  const [revision, setRevision] = useState(0)
  const [target, setTarget] = useState('')
  const [busy, B] = useState(false)
  const [error, E] = useState('')
  const [message, M] = useState('')
  const [opened, setOpened] = useState(false)
  const { rows, error: loadError, loading } = useTemplates(revision, opened)
  async function save() {
    if (
      target &&
      !confirm(
        'Remplacer le contenu de ce modèle par la configuration actuelle? Les événements déjà créés ne seront pas modifiés.'
      )
    )
      return
    B(true)
    E('')
    M('')
    try {
      await call('admin_save_event_template', {
        p_challenge: event.id,
        p_name: name,
        p_description: description,
        p_template: target || null
      })
      M('Modèle enregistré dans la bibliothèque.')
      setRevision((v) => v + 1)
    } catch (e) {
      E(err(e))
    } finally {
      B(false)
    }
  }
  return (
    <details className="admin-block" onToggle={(e) => setOpened(e.currentTarget.open)}>
      <summary>Enregistrer comme modèle</summary>
      <p className="sub">
        Copie la configuration, les barèmes et les récompenses, sans participants, activités,
        équipes ou codes d’invitation.
      </p>
      <form
        onSubmit={(e) => {
          e.preventDefault()
          void save()
        }}
      >
        <label>
          Destination
          <select
            disabled={loading || busy}
            value={target}
            onChange={(e) => {
              setTarget(e.target.value)
              const t = rows.find((x) => x.id === e.target.value)
              if (t) {
                setName(t.name)
                setDescription(t.description)
              }
            }}
          >
            <option value="">Nouveau modèle</option>
            {rows.map((t) => (
              <option key={t.id} value={t.id}>
                {t.name}
              </option>
            ))}
          </select>
        </label>
        <label>
          Nom du modèle
          <input required maxLength={100} value={name} onChange={(e) => setName(e.target.value)} />
        </label>
        <label>
          Description du modèle
          <textarea
            rows={2}
            maxLength={1000}
            value={description}
            onChange={(e) => setDescription(e.target.value)}
          />
        </label>
        <button disabled={busy || loading || !name.trim()}>Enregistrer le modèle</button>
      </form>
      {(error || loadError) && (
        <p role="alert">
          {error || loadError}{' '}
          {loadError && (
            <button type="button" className="link" onClick={() => setRevision((v) => v + 1)}>
              Réessayer
            </button>
          )}
        </p>
      )}
      {message && <p role="status">{message}</p>}
    </details>
  )
}
export function EventValidation({ cid, revision }: { cid: string; revision: number }) {
  const [result, setResult] = useState<{
    errors: string[]
    warnings: string[]
    sports: number
  } | null>(null)
  const [error, E] = useState('')
  const [retry, setRetry] = useState(0)
  useEffect(() => {
    const c = new AbortController()
    setResult(null)
    E('')
    void call<{ errors: string[]; warnings: string[]; sports: number }>(
      'admin_event_validation',
      { p_challenge: cid },
      c.signal
    )
      .then((x) => {
        if (!c.signal.aborted) setResult(x)
      })
      .catch((e) => {
        if (!c.signal.aborted) E(err(e))
      })
    return () => c.abort()
  }, [cid, revision, retry])
  return (
    <div className="admin-block">
      <h3>Vérification du brouillon</h3>
      {error ? (
        <p role="alert">
          {error}{' '}
          <button type="button" className="link" onClick={() => setRetry((v) => v + 1)}>
            Réessayer
          </button>
        </p>
      ) : !result ? (
        <p>Vérification…</p>
      ) : (
        <>
          <p>{result.sports} barème(s)</p>
          {!result.errors.length && !result.warnings.length && (
            <p>Les contrôles de base sont réussis.</p>
          )}
          {result.errors.map((x) => (
            <p key={x} className="admin-error">
              {x}
            </p>
          ))}
          {result.warnings.map((x) => (
            <p key={x} className="notice">
              {x}
            </p>
          ))}
        </>
      )}
    </div>
  )
}
export default function EventTemplateWizard({
  onCreated
}: {
  onCreated: (id: string) => Promise<void>
}) {
  const [revision, R] = useState(0),
    { rows, error: loadError, loading } = useTemplates(revision),
    [selected, setSelected] = useState(builtins[0]),
    [step, setStep] = useState(0),
    [busy, B] = useState(false),
    [error, E] = useState(''),
    [created, setCreated] = useState('')
  const [name, N] = useState('')
  const [start, setStart] = useState('')
  const [end, setEnd] = useState('')
  const [description, D] = useState('')
  const [theme, T] = useState('original')
  const [style, Style] = useState('standard')
  const [motto, M] = useState('')
  const [emblem, setEmblem] = useState('trophy:emerald')
  const [mode, setMode] = useState<'public' | 'private'>('public')
  const [listed, setListed] = useState(true)
  const [preview, setPreview] = useState(true)
  const [registration, setRegistration] = useState(true)
  const [size, setSize] = useState('')
  const [scoring, setScoring] = useState('sum')
  async function choose(t: Template) {
    B(true)
    E('')
    try {
      let d: Defaults = t.defaults ?? {}
      if (t.updated_at) {
        const saved = await call<Defaults | null>('admin_event_template_defaults', {
          p_template: t.id
        })
        if (!saved) throw Error('Ce modèle n’est plus disponible. Actualise la bibliothèque.')
        d = saved
      }
      setSelected(t)
      N(t.name)
      D(d.description ?? '')
      T(d.visual_theme ?? (t.theme || 'original'))
      Style(d.visual_style ?? (t.style || 'standard'))
      M(d.motto ?? t.motto ?? '')
      setEmblem(d.emblem ?? (t.emblem || 'trophy:neutral'))
      setMode(d.access_mode ?? 'public')
      setListed(d.listed !== false)
      setPreview(d.outsider_preview !== false)
      setRegistration(d.registration_open !== false)
      setSize(d.max_team_size == null ? '' : String(d.max_team_size))
      setScoring(d.team_scoring ?? 'sum')
      setStep(1)
    } catch (e) {
      E(err(e))
    } finally {
      B(false)
    }
  }
  async function remove(t: Template) {
    if (
      !confirm(
        'Supprimer ce modèle de la bibliothèque? Les événements existants ne seront pas modifiés.'
      )
    )
      return
    B(true)
    E('')
    try {
      await call('admin_delete_event_template', { p_template: t.id })
      R((v) => v + 1)
    } catch (e) {
      E(err(e))
    } finally {
      B(false)
    }
  }
  const duration = start && end ? (Date.parse(end) - Date.parse(start)) / 86400000 : NaN
  const valid =
      !!name.trim() &&
      name.trim().length <= 100 &&
      Number.isFinite(duration) &&
      duration >= 0 &&
      duration <= 3660,
    validSize =
      size === '' || (Number.isInteger(Number(size)) && Number(size) >= 1 && Number(size) <= 10000)
  async function create() {
    if (!valid || !validSize || busy) return
    B(true)
    E('')
    try {
      const id =
        created ||
        (await call<string>('admin_create_from_template', {
          p_template: selected.id,
          p_name: name,
          p_start: start,
          p_end: end,
          p_description: description,
          p_theme: theme,
          p_style: style,
          p_motto: motto,
          p_emblem: emblem,
          p_mode: mode,
          p_listed: listed,
          p_preview: preview,
          p_registration: registration,
          p_team_size: size === '' ? null : Number(size),
          p_scoring: scoring
        }))
      setCreated(id)
      await onCreated(id)
      setCreated('')
      setStep(0)
    } catch (e) {
      E(err(e))
    } finally {
      B(false)
    }
  }
  return (
    <div className="event-template-wizard">
      <div className="event-wizard-steps" aria-label="Étapes de création">
        {['Modèle', 'Informations', 'Identité', 'Fonctionnement', 'Vérification'].map((s, i) => (
          <span className={step === i ? 'selected' : ''} key={s}>
            {i + 1}. {s}
          </span>
        ))}
      </div>
      {(error || loadError) && (
        <p role="alert" className="admin-error">
          {error || loadError}{' '}
          {loadError && (
            <button className="link" onClick={() => R((v) => v + 1)}>
              Réessayer
            </button>
          )}
        </p>
      )}
      {step === 0 ? (
        <>
          <h3>Bibliothèque de modèles</h3>
          <p className="sub">
            Chaque modèle crée un brouillon indépendant. Tu pourras modifier tous les barèmes, bonus
            et succès ensuite.
          </p>
          <div className="event-template-grid">
            {[...builtins, ...rows].map((t) => (
              <article className="admin-block event-template-card" key={t.id}>
                <IdentityPreview name={t.name} theme={t.theme} style={t.style} emblem={t.emblem} />
                <p>{t.description}</p>
                <small>
                  {t.sport_count} sport(s)
                  {t.duration ? ' · ' + t.duration + ' jours à l’origine' : ''}
                </small>
                <button type="button" disabled={busy} onClick={() => void choose(t)}>
                  Utiliser ce modèle
                </button>
                {t.updated_at && (
                  <button
                    type="button"
                    className="link danger"
                    disabled={busy}
                    onClick={() => void remove(t)}
                  >
                    Supprimer le modèle
                  </button>
                )}
              </article>
            ))}
          </div>
          {loading && <p role="status">Chargement des modèles enregistrés…</p>}
        </>
      ) : (
        <>
          <p className="sub">Modèle sélectionné : {selected.name}</p>
          {step === 1 && (
            <>
              <div className="fields">
                <label>
                  Nom
                  <input
                    required
                    maxLength={100}
                    value={name}
                    onChange={(e) => N(e.target.value)}
                  />
                </label>
                <label>
                  Début
                  <input
                    type="date"
                    required
                    value={start}
                    onChange={(e) => setStart(e.target.value)}
                  />
                </label>
                <label>
                  Fin
                  <input
                    type="date"
                    min={start}
                    required
                    value={end}
                    onChange={(e) => setEnd(e.target.value)}
                  />
                </label>
              </div>
              {duration > 3660 && <p role="alert">La période ne peut pas dépasser 3 660 jours.</p>}
              <label>
                Description
                <textarea
                  maxLength={3000}
                  rows={4}
                  value={description}
                  onChange={(e) => D(e.target.value)}
                />
              </label>
            </>
          )}
          {step === 2 && (
            <>
              <IdentityPreview
                name={name}
                theme={theme}
                style={style}
                motto={motto}
                emblem={emblem}
              />
              <h4>Style de l’interface</h4>
              <StylePicker value={style} onChange={Style} />
              <h4>Palette de couleurs</h4>
              <ThemePicker value={theme} onChange={T} />
              <InterfacePreview theme={theme} style={style} />
              <label>
                Devise (facultative)
                <input maxLength={120} value={motto} onChange={(e) => M(e.target.value)} />
              </label>
              <MedalPicker value={emblem} onChange={setEmblem} disabled={busy} legend="Emblème" />
            </>
          )}
          {step === 3 && (
            <>
              <label>
                Type d’événement
                <select
                  value={mode}
                  onChange={(e) => setMode(e.target.value as 'public' | 'private')}
                >
                  <option value="public">Public</option>
                  <option value="private">Privé</option>
                </select>
              </label>
              <label className="check-label">
                <input
                  type="checkbox"
                  checked={listed}
                  onChange={(e) => setListed(e.target.checked)}
                />{' '}
                Répertorier dans le catalogue
              </label>
              <label className="check-label">
                <input
                  type="checkbox"
                  checked={mode === 'public' && preview}
                  disabled={mode === 'private'}
                  onChange={(e) => setPreview(e.target.checked)}
                />{' '}
                Autoriser la consultation publique des résultats et barèmes
              </label>
              <label className="check-label">
                <input
                  type="checkbox"
                  checked={registration}
                  onChange={(e) => setRegistration(e.target.checked)}
                />{' '}
                Ouvrir les inscriptions après publication
              </label>
              <label>
                Taille maximale des équipes (vide = illimitée)
                <input
                  type="number"
                  min={1}
                  max={10000}
                  value={size}
                  onChange={(e) => setSize(e.target.value)}
                />
              </label>
              <label>
                Classement par équipe
                <select value={scoring} onChange={(e) => setScoring(e.target.value)}>
                  <option value="sum">Somme</option>
                  <option value="average">Moyenne</option>
                </select>
              </label>
            </>
          )}
          {step === 4 && (
            <>
              <IdentityPreview
                name={name}
                theme={theme}
                style={style}
                motto={motto}
                emblem={emblem}
              />
              <InterfacePreview theme={theme} style={style} />
              <p>
                {formatDateRange(start, end)} · {mode === 'private' ? 'Privé' : 'Public'}
              </p>
              <p>
                {selected.sport_count} sports à la création. Tous les modules de bonus, les succès
                et les barèmes sont accessibles dans le brouillon.
              </p>
              {size !== '' && Number(size) < 3 && (
                <p className="notice">
                  Vérifie les conditions des bonus de groupe et succès d’équipe dans le brouillon.
                </p>
              )}
              <p className="sub">Aucune publication automatique.</p>
            </>
          )}
          <div className="admin-actions">
            <button
              type="button"
              className="outline"
              disabled={busy || !!created}
              onClick={() => setStep((v) => v - 1)}
            >
              Précédent
            </button>
            {step < 4 ? (
              <button
                type="button"
                disabled={busy || (step === 1 && !valid) || (step === 3 && !validSize)}
                onClick={() => setStep((v) => v + 1)}
              >
                Continuer
              </button>
            ) : (
              <button
                type="button"
                disabled={busy || !valid || !validSize}
                onClick={() => void create()}
              >
                {busy ? 'Création…' : created ? 'Ouvrir le brouillon' : 'Créer le brouillon'}
              </button>
            )}
          </div>
        </>
      )}
    </div>
  )
}
