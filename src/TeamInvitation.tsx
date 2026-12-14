import { useEffect, useRef, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
import { teamInvitationLink } from './team-invite.mjs'
import type { TeamInvitation } from './team-invite.mjs'
import { Glyph } from './ui'
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
export function TeamInviteShare({ edition, code }: { edition: string; code: string }) {
  const link = teamInvitationLink(window.location.href, edition, code)
  const [open, setOpen] = useState(false)
  const [image, setImage] = useState('')
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const qrCache = useRef<{ link: string; image: string } | null>(null)
  useEffect(() => {
    if (!message) return
    const timer = window.setTimeout(() => setMessage(''), 5000)
    return () => window.clearTimeout(timer)
  }, [message])
  useEffect(() => {
    if (!open) return
    if (qrCache.current?.link === link) {
      setImage(qrCache.current.image)
      return
    }
    let live = true
    setImage('')
    setError('')
    import('qrcode')
      .then(({ default: QRCode }) =>
        QRCode.toDataURL(link, { width: 480, margin: 4, errorCorrectionLevel: 'M' })
      )
      .then((v) => {
        if (live) {
          qrCache.current = { link, image: v }
          setImage(v)
        }
      })
      .catch((e) => {
        if (live) setError(err(e))
      })
    return () => {
      live = false
    }
  }, [open, link])
  return (
    <div className="team-share">
      <label>
        Lien d’invitation
        <input readOnly value={link} onFocus={(e) => e.target.select()} />
      </label>
      <div className="admin-actions">
        <button
          type="button"
          className="outline"
          onClick={async () => {
            try {
              await navigator.clipboard.writeText(link)
              setMessage('Lien copié.')
            } catch {
              setMessage('Sélectionne le lien pour le copier manuellement.')
            }
          }}
        >
          <Glyph name="copy" size={18} /> Copier le lien
        </button>
        <button
          type="button"
          className="outline"
          aria-expanded={open}
          onClick={() => setOpen((v) => !v)}
        >
          {open ? 'Masquer le QR code' : 'Afficher le QR code'}
        </button>
      </div>
      {message && <small role="status">{message}</small>}
      {open && (
        <div className="bonus-qr">
          {image ? (
            <>
              <img src={image} width={220} height={220} alt="QR code pour rejoindre l’équipe" />
              <a className="qr-download" href={image} download="invitation-equipe.png">
                Télécharger le QR code
              </a>
            </>
          ) : !error ? (
            <p role="status">Génération du QR code…</p>
          ) : (
            <p role="alert">{error}</p>
          )}
        </div>
      )}
    </div>
  )
}
type Preview = {
  challenge_id: string
  challenge_name: string
  team_id: string
  team_name: string
  motto: string
  members: number
  max_team_size: number | null
  already_member: boolean
  other_team: boolean
  enrolled: boolean
}
export function TeamInviteClaim({
  invitation,
  onDismiss,
  onJoined
}: {
  invitation: TeamInvitation
  onDismiss: () => void
  onJoined: (id: string) => Promise<void>
}) {
  const [preview, setPreview] = useState<Preview | null>(null)
  const [loading, setLoading] = useState(true)
  const [busy, setBusy] = useState(false)
  const [error, E] = useState('')
  const [reload, setReload] = useState(0)
  const joining = useRef(false)
  useEffect(() => {
    const c = new AbortController()
    setLoading(true)
    setPreview(null)
    E('')
    async function load() {
      try {
        if (!db) throw Error('Supabase non configuré')
        const { data, error } = await readWithTimeout(
          db.rpc('team_invitation_preview', {
            p_challenge: invitation.edition,
            p_code: invitation.code
          }),
          20000,
          c.signal
        )
        if (error) throw error
        if (!data) throw Error('Invitation invalide, expirée ou inscriptions fermées.')
        if (!c.signal.aborted) setPreview(data as Preview)
      } catch (e) {
        if (!c.signal.aborted) E(err(e))
      } finally {
        if (!c.signal.aborted) setLoading(false)
      }
    }
    void load()
    return () => c.abort()
  }, [invitation.edition, invitation.code, reload])
  const full =
    !!preview && preview.max_team_size != null && preview.members >= preview.max_team_size
  async function join() {
    if (
      !db ||
      joining.current ||
      busy ||
      !preview ||
      preview.other_team ||
      (!preview.already_member && full)
    )
      return
    joining.current = true
    setBusy(true)
    E('')
    try {
      if (!preview.already_member) {
        const { error } = await db.rpc('accept_team_invitation', {
          p_challenge: invitation.edition,
          p_code: invitation.code
        })
        if (error) throw error
      }
      await onJoined(invitation.edition)
    } catch (e) {
      E(err(e))
    } finally {
      joining.current = false
      setBusy(false)
    }
  }
  return (
    <section className="team-invitation-notice">
      <h2 className="section-title section-title-blue">
        <Glyph name="team" /> Invitation à rejoindre une équipe
      </h2>
      {loading ? (
        <p role="status">Vérification de l’invitation…</p>
      ) : (
        preview && (
          <>
            <h3>{preview.team_name}</h3>
            {preview.motto && <p className="team-motto">{preview.motto}</p>}
            <p>
              {preview.challenge_name} · {preview.members} membre{preview.members === 1 ? '' : 's'}
              {preview.max_team_size != null ? ' / ' + preview.max_team_size : ''}
            </p>
            {preview.other_team ? (
              <p>Tu fais déjà partie d’une autre équipe pour cette édition.</p>
            ) : preview.already_member ? (
              <p>Tu fais déjà partie de cette équipe.</p>
            ) : full ? (
              <p>Cette équipe est complète.</p>
            ) : (
              <p>
                {!preview.enrolled ? 'En confirmant, tu t’inscris aussi à cette édition. ' : ''}Le
                choix d’équipe est définitif pour cette édition.
              </p>
            )}
            {!preview.other_team && (preview.already_member || !full) && (
              <button type="button" disabled={busy} onClick={() => void join()}>
                {preview.already_member ? 'Voir mon équipe' : 'Confirmer et rejoindre'}
              </button>
            )}
          </>
        )
      )}
      {error && (
        <p role="alert" className="admin-error">
          {error}{' '}
          <button
            type="button"
            className="link"
            disabled={busy}
            onClick={() => setReload((v) => v + 1)}
          >
            Réessayer
          </button>
        </p>
      )}
      <button type="button" className="link" disabled={busy} onClick={onDismiss}>
        Fermer l’invitation
      </button>
    </section>
  )
}
