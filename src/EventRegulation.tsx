import { useEffect, useRef, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'

const limit = 12000
const message = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)

async function readRegulation(id: string, code: string | null, signal: AbortSignal) {
  if (!db) throw Error('Supabase non configuré')
  const { data, error } = await readWithTimeout(
    db.rpc('get_event_regulation', { p_challenge: id, p_code: code }),
    20000,
    signal
  )
  if (error) throw error
  return typeof data === 'string' ? data : null
}

// Mount the reader only when opened: no additional requests for unopened cards.
export function EventRegulation({
  id,
  code = null,
  revision = 0,
  label = 'Règlement du challenge'
}: {
  id: string
  code?: string | null
  revision?: number
  label?: string
}) {
  const [open, setOpen] = useState(false)
  return (
    <details className="event-regulation" onToggle={(e) => setOpen(e.currentTarget.open)}>
      <summary>{label}</summary>
      {open && (
        <RegulationContent key={id + '|' + (code ?? '')} id={id} code={code} revision={revision} />
      )}
    </details>
  )
}
function RegulationContent({
  id,
  code,
  revision
}: {
  id: string
  code: string | null
  revision: number
}) {
  const [body, setBody] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [retry, setRetry] = useState(0)
  useEffect(() => {
    const controller = new AbortController()
    setLoading(true)
    setBody(null)
    setError('')
    void readRegulation(id, code, controller.signal)
      .then((value) => {
        if (!controller.signal.aborted) setBody(value)
      })
      .catch((e) => {
        if (!controller.signal.aborted) setError(message(e))
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false)
      })
    return () => controller.abort()
  }, [id, code, revision, retry])
  if (loading)
    return (
      <p role="status" className="sub">
        Chargement du règlement…
      </p>
    )
  if (error)
    return (
      <p role="alert">
        Règlement indisponible.{' '}
        <button type="button" className="link" onClick={() => setRetry((v) => v + 1)}>
          Réessayer
        </button>
      </p>
    )
  if (body === null)
    return <p className="sub">Le règlement n’est pas accessible avec cet accès à l’événement.</p>
  if (!body) return <p className="sub">Aucun règlement personnalisé pour cet événement.</p>
  return <div className="event-regulation-text">{body}</div>
}

export function EventRegulationEditor({
  event,
  onSaved
}: {
  event: { id: string; status: string; archived?: boolean }
  onSaved: () => Promise<void>
}) {
  const [body, Body] = useState('')
  const [saved, setSaved] = useState('')
  const [loaded, setLoaded] = useState(false)
  const [loading, Loading] = useState(true)
  const [busy, setBusy] = useState(false)
  const [error, ErrorText] = useState('')
  const [notice, setNotice] = useState('')
  const [retry, Retry] = useState(0)
  const saving = useRef(false)
  const locked = !!event.archived || !['draft', 'published'].includes(event.status)
  useEffect(() => {
    const controller = new AbortController()
    Loading(true)
    setLoaded(false)
    ErrorText('')
    setNotice('')
    void readRegulation(event.id, null, controller.signal)
      .then((value) => {
        if (controller.signal.aborted) return
        if (value === null) throw Error('Accès refusé')
        Body(value)
        setSaved(value)
        setLoaded(true)
      })
      .catch((e) => {
        if (!controller.signal.aborted) ErrorText(message(e))
      })
      .finally(() => {
        if (!controller.signal.aborted) Loading(false)
      })
    return () => controller.abort()
  }, [event.id, retry])
  async function save() {
    if (!db || saving.current || locked || !loaded || body.length > limit) return
    saving.current = true
    setBusy(true)
    ErrorText('')
    setNotice('')
    try {
      const { data, error } = await db.rpc('admin_save_event_regulation', {
        p_challenge: event.id,
        p_body: body
      })
      if (error) throw error
      const value = typeof data === 'string' ? data : ''
      Body(value)
      setSaved(value)
      setNotice('Règlement enregistré.')
      try {
        await onSaved()
      } catch {
        ErrorText('Règlement enregistré, mais actualisation incomplète.')
      }
    } catch (e) {
      ErrorText(message(e))
    } finally {
      saving.current = false
      setBusy(false)
    }
  }
  return (
    <div className="event-access-editor event-regulation-editor">
      <h3>Règlement du challenge</h3>
      <p className="sub">
        Facultatif. Ajoute les conditions de participation, les consignes de déclaration, les règles
        de fair-play ou les coordonnées de l’organisation. Le texte est visible selon les paramètres
        d’accès de cet événement.
      </p>
      {loading ? (
        <p role="status">Chargement du règlement…</p>
      ) : loaded ? (
        <form
          onSubmit={(e) => {
            e.preventDefault()
            void save()
          }}
        >
          <label>
            Règlement
            <textarea
              rows={9}
              maxLength={limit}
              value={body}
              readOnly={locked}
              disabled={busy}
              onChange={(e) => {
                Body(e.target.value)
                setNotice('')
              }}
              placeholder={'Participation\n\nDéclaration des activités\n\nFair-play'}
            />
          </label>
          <small className="sub">
            {body.length.toLocaleString('fr-CA')} / {limit.toLocaleString('fr-CA')} caractères
            {locked ? ' · Édition en lecture seule' : ''}
          </small>
          {!locked && (
            <div className="admin-actions">
              <button type="submit" disabled={busy || body === saved}>
                {busy ? 'Enregistrement…' : 'Enregistrer le règlement'}
              </button>
              <button
                type="button"
                className="outline"
                disabled={busy || body === saved}
                onClick={() => {
                  Body(saved)
                  setNotice('')
                  ErrorText('')
                }}
              >
                Annuler les modifications
              </button>
            </div>
          )}
        </form>
      ) : (
        <button type="button" className="outline" onClick={() => Retry((v) => v + 1)}>
          Réessayer
        </button>
      )}
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
      {notice && (
        <p role="status" className="notice">
          {notice}
        </p>
      )}
    </div>
  )
}
