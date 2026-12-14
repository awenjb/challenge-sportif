import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useRef, useState } from 'react'
import { db } from './supabase'
import { bonusLink } from './bonus-utils.mjs'
import { FeatureToggle } from './BonusFeatureToggle'
type Bonus = {
  id: string
  token: string
  title: string
  description: string
  points: number
  starts_on: string
  ends_on: string
  enabled: boolean
  featured?: boolean
  claim_count: number
}
type Edition = {
  id: string
  starts_on: string
  ends_on: string
  status: string
  archived?: boolean
}
type Offer = {
  title: string
  description: string
  points: number
  challenge_id: string
  challenge_name: string
  starts_on: string
  ends_on: string
  claimed: boolean
  eligible: boolean
}
export type BonusActivity = { id: string; activity_date: string; title: string; points: number }
export type ClaimedBonus = { challenge_id: string; title: string; points: number }
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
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
function BonusQR({ token, title }: { token: string; title: string }) {
  const [image, setImage] = useState('')
  const [error, setError] = useState('')
  const [copied, setCopied] = useState(false)
  const link = bonusLink(window.location.href, token)
  useEffect(() => {
    let live = true
    setImage('')
    setError('')
    import('qrcode')
      .then(({ default: QRCode }) =>
        QRCode.toDataURL(link, { width: 600, margin: 4, errorCorrectionLevel: 'M' })
      )
      .then((x) => {
        if (live) setImage(x)
      })
      .catch((e) => {
        if (live) setError(err(e))
      })
    return () => {
      live = false
    }
  }, [link])
  return (
    <div className="bonus-qr">
      {image && <img src={image} width={240} height={240} alt={'QR code : ' + title} />}
      <label>
        Lien de validation
        <input readOnly value={link} onFocus={(e) => e.target.select()} />
      </label>
      <div className="admin-actions">
        <button
          type="button"
          className="outline"
          onClick={async () => {
            try {
              await navigator.clipboard.writeText(link)
              setCopied(true)
            } catch {
              setError('Copie le lien dans le champ ci-dessus.')
            }
          }}
        >
          {copied ? 'Lien copié' : 'Copier le lien'}
        </button>
        {image && (
          <a className="qr-download" href={image} download={'bonus-' + token.slice(0, 8) + '.png'}>
            Télécharger le QR code
          </a>
        )}
      </div>
      {error && <p role="alert">{error}</p>}
      <small>
        Le QR est généré localement. Toute personne inscrite à l’édition qui possède ce lien peut
        réclamer le bonus pendant sa validité.
      </small>
    </div>
  )
}
export function BonusAdmin({
  edition,
  onChange
}: {
  edition: Edition
  onChange: () => Promise<void>
}) {
  const [rows, setRows] = useState<Bonus[]>([])
  const [title, setTitle] = useState('')
  const [description, setDescription] = useState('')
  const [points, setPoints] = useState('10')
  const [start, setStart] = useState(edition.starts_on)
  const [end, setEnd] = useState(edition.ends_on)
  const [busy, setBusy] = useState(false)
  const [error, X] = useState('')
  const [message, setMessage] = useState('')
  const [selected, setSelected] = useState('')
  const [revision, setRevision] = useState(0)
  const [loadingRows, setLoadingRows] = useState(true)
  const [editing, setEditing] = useState('')
  const editor = useRef<HTMLDetailsElement>(null)
  const reset = () => {
    setEditing('')
    setTitle('')
    setDescription('')
    setPoints('10')
    setStart(edition.starts_on)
    setEnd(edition.ends_on)
  }
  const locked = edition.archived || edition.status === 'closed'
  useEffect(() => {
    let live = true
    setLoadingRows(true)
    rpc<Bonus[]>('admin_bonus_list', { p_challenge: edition.id })
      .then((x) => {
        if (live) setRows(x)
      })
      .catch((e) => {
        if (live) X(err(e))
      })
      .finally(() => {
        if (live) setLoadingRows(false)
      })
    return () => {
      live = false
    }
  }, [edition.id, revision])
  async function run(fn: () => Promise<void>) {
    if (busy || locked || loadingRows) return
    setBusy(true)
    X('')
    setMessage('')
    try {
      await fn()
      setLoadingRows(true)
      setRevision((v) => v + 1)
      setMessage('Modification enregistrée.')
      try {
        await onChange()
      } catch (e) {
        X('Modification enregistrée, mais actualisation incomplète : ' + err(e))
      }
    } catch (e) {
      X(err(e))
    } finally {
      setBusy(false)
    }
  }
  return (
    <>
      <h3>Activités bonus</h3>
      <p>
        Crée une activité spéciale avec des points fixes. Chaque participant inscrit peut la
        réclamer une seule fois.
      </p>
      {error && (
        <p className="admin-error" role="alert">
          {error}
        </p>
      )}
      {message && (
        <p className="notice" role="status">
          {message}
        </p>
      )}
      <details ref={editor} className="bonus-create">
        <summary>{editing ? 'Modifier une activité bonus' : 'Créer une activité bonus'}</summary>
        <form
          className="admin-block"
          onSubmit={(e) => {
            e.preventDefault()
            if (busy || locked || loadingRows) return
            if (
              editing &&
              !confirm(
                'Modifier ce bonus? Les points déjà réclamés restent acquis au montant initial.'
              )
            )
              return
            void run(async () => {
              const args = {
                p_challenge: edition.id,
                p_title: title,
                p_description: description,
                p_points: Number(points),
                p_start: start,
                p_end: end
              }
              if (editing) {
                await rpc('admin_edit_qr_bonus', { ...args, p_id: editing })
                setSelected(editing)
              } else {
                setSelected(await rpc<string>('admin_create_bonus', args))
              }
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
            Description (facultative)
            <textarea
              maxLength={2000}
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              disabled={locked}
            />
          </label>
          <div className="fields">
            <label>
              Points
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
            <label>
              Valide du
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
          <div className="admin-actions">
            <button disabled={busy || locked || loadingRows}>
              {editing ? 'Enregistrer' : 'Générer le bonus et le QR code'}
            </button>
            {editing && (
              <button type="button" className="outline" disabled={busy} onClick={reset}>
                Annuler
              </button>
            )}
          </div>
        </form>
      </details>
      <h3>Activités bonus créées ({rows.length})</h3>
      {loadingRows ? (
        <p className="sub">Actualisation des bonus…</p>
      ) : (
        !rows.length && <p>Aucune activité bonus créée.</p>
      )}
      {rows.map((r) => (
        <article className="admin-block" key={r.id}>
          <h3>
            {r.title} · +{fmt(r.points)} pts
          </h3>
          <p>
            {formatDateRange(r.starts_on, r.ends_on)} · {r.enabled ? 'Activé' : 'Désactivé'} ·{' '}
            {r.claim_count} validation(s)
          </p>
          {r.description && <p>{r.description}</p>}
          <FeatureToggle
            checked={!!r.featured}
            disabled={busy || locked || loadingRows}
            onChange={(value) =>
              void run(() =>
                rpc('admin_set_bonus_featured', {
                  p_challenge: edition.id,
                  p_kind: 'qr',
                  p_id: r.id,
                  p_featured: value
                })
              )
            }
          />
          <div className="admin-actions">
            <button
              type="button"
              className="outline"
              disabled={busy || locked || loadingRows}
              onClick={() => {
                setEditing(r.id)
                setTitle(r.title)
                setDescription(r.description)
                setPoints(String(r.points))
                setStart(r.starts_on)
                setEnd(r.ends_on)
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
              disabled={busy || locked || loadingRows}
              onClick={() => {
                if (
                  confirm(
                    'Supprimer définitivement « ' +
                      r.title +
                      ' »? Les ' +
                      r.claim_count +
                      ' validations et leurs points seront retirés. Le QR code ne sera plus valide.'
                  )
                )
                  void run(async () => {
                    await rpc('admin_delete_bonus_definition', {
                      p_challenge: edition.id,
                      p_id: r.id,
                      p_kind: 'qr'
                    })
                    if (editing === r.id) reset()
                    if (selected === r.id) setSelected('')
                  })
              }}
            >
              Supprimer
            </button>
            <button className="outline" onClick={() => setSelected(selected === r.id ? '' : r.id)}>
              {selected === r.id ? 'Masquer le QR code' : 'Afficher le QR code'}
            </button>
            <button
              className={r.enabled ? 'outline' : 'reward-reactivate'}
              disabled={busy || locked || loadingRows}
              onClick={() => {
                if (
                  confirm(
                    r.enabled
                      ? 'Désactiver ce bonus? Les points déjà obtenus restent acquis.'
                      : 'Réactiver ce bonus?'
                  )
                )
                  void run(() =>
                    rpc('admin_set_bonus_enabled', { p_event: r.id, p_enabled: !r.enabled })
                  )
              }}
            >
              {r.enabled ? 'Désactiver' : 'Réactiver'}
            </button>
          </div>
          {selected === r.id && <BonusQR token={r.token} title={r.title} />}
        </article>
      ))}
    </>
  )
}
export function BonusClaim({
  token,
  onDismiss,
  onClaimed
}: {
  token: string
  onDismiss: () => void
  onClaimed: (result: ClaimedBonus) => void
}) {
  const [offer, setOffer] = useState<Offer | null>(null)
  const [loading, setLoading] = useState(true)
  const [busy, B] = useState(false)
  const [error, E] = useState('')
  useEffect(() => {
    let live = true
    setLoading(true)
    E('')
    setOffer(null)
    rpc<Offer | null>('inspect_bonus', { p_token: token })
      .then((x) => {
        if (live) {
          setOffer(x)
          if (!x) E('Bonus introuvable ou non publié.')
        }
      })
      .catch((e) => {
        if (live) E(err(e))
      })
      .finally(() => {
        if (live) setLoading(false)
      })
    return () => {
      live = false
    }
  }, [token])
  return (
    <section className="bonus-claim">
      <div className="section-heading">
        <h2>Activité bonus</h2>
        <button className="outline" onClick={onDismiss} disabled={busy}>
          Fermer
        </button>
      </div>
      {loading ? (
        <p>Vérification du QR code…</p>
      ) : (
        offer && (
          <>
            <h3>
              {offer.title} · +{fmt(offer.points)} pts
            </h3>
            <p>
              {offer.challenge_name} · {formatDateRange(offer.starts_on, offer.ends_on)}
            </p>
            {offer.description && <p>{offer.description}</p>}
            {offer.claimed ? (
              <p className="notice">Ce bonus est déjà dans ton profil.</p>
            ) : offer.eligible ? (
              <button
                disabled={busy}
                onClick={async () => {
                  B(true)
                  E('')
                  try {
                    onClaimed(await rpc<ClaimedBonus>('claim_bonus', { p_token: token }))
                  } catch (e) {
                    E(err(e))
                  } finally {
                    B(false)
                  }
                }}
              >
                Ajouter le bonus à mon profil
              </button>
            ) : (
              <p>
                Bonus indisponible actuellement. Tu dois être inscrit à cette édition et la période
                de validation doit être ouverte.
              </p>
            )}
          </>
        )
      )}
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
    </section>
  )
}
