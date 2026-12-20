import { useEffect, useState } from 'react'
import { db } from './supabase'
import { youtubeId } from './site-utils.mjs'
export type SiteHome = { title: string; body: string; youtube_id: string | null }
export const defaultHome: SiteHome = {
  title: 'Toutes les activités comptent.',
  body: 'Bienvenue sur ZeChallenge sportif! Relève des défis sportifs, suis un programme d’entraînement et progresse à ton rythme.',
  youtube_id: null
}
export async function fetchHome(): Promise<SiteHome> {
  if (!db) return defaultHome
  const { data, error } = await db.rpc('get_site_home')
  if (error) throw error
  return data as SiteHome
}
export function Landing({
  content,
  connected,
  name,
  onContinue,
  onDiscover
}: {
  content: SiteHome
  connected: boolean
  name?: string
  onContinue: () => void
  onDiscover: () => void
}) {
  return (
    <div className="landing">
      {connected ? (
        <section className="landing-welcome">
          <h1>{name ? 'Bonjour ' + name + '!' : 'Bienvenue!'}</h1>
          <p>Retrouve tes événements et suis tes progrès.</p>
        </section>
      ) : (
        <section className="hero landing-hero landing-neutral">
          <div className="landing-copy">
            <small>ZECHALLENGE SPORTIF</small>
            <h1>{content.title}</h1>
            <p className="landing-body">{content.body}</p>
            <div className="landing-actions">
              <button type="button" className="hero-action" onClick={onContinue}>
                Créer mon compte
              </button>
              <button type="button" className="hero-secondary" onClick={onDiscover}>
                Découvrir les événements
              </button>
            </div>
          </div>
        </section>
      )}
    </div>
  )
}
export function LandingVideo({ content }: { content: SiteHome }) {
  const [play, setPlay] = useState(false)
  useEffect(() => setPlay(false), [content.youtube_id])
  return (
    <>
      {content.youtube_id && (
        <section className="landing-video">
          <h2>Découvrir ZeChallenge sportif en vidéo</h2>
          <div className="video-frame">
            {play ? (
              <iframe
                title="Vidéo de présentation de ZeChallenge sportif"
                src={'https://www.youtube-nocookie.com/embed/' + content.youtube_id}
                allow="encrypted-media; picture-in-picture; fullscreen"
                allowFullScreen
                referrerPolicy="strict-origin-when-cross-origin"
              />
            ) : (
              <div className="video-placeholder">
                <button type="button" className="video-play" onClick={() => setPlay(true)}>
                  <svg
                    width="28"
                    height="28"
                    viewBox="0 0 24 24"
                    fill="currentColor"
                    aria-hidden="true"
                  >
                    <path d="M8 5v14l11-7z" />
                  </svg>
                  Lire la vidéo
                </button>
                <small>Vidéo YouTube chargée uniquement au clic.</small>
              </div>
            )}
          </div>
          <p>
            <a
              href={'https://www.youtube.com/watch?v=' + content.youtube_id}
              target="_blank"
              rel="noreferrer"
            >
              Regarder sur YouTube
            </a>
          </p>
        </section>
      )}
    </>
  )
}
export function HomeEditor({ onSaved }: { onSaved: () => Promise<void> }) {
  const [content, setContent] = useState<SiteHome | null>(null)
  const [retry, setRetry] = useState(0)
  const [url, setUrl] = useState('')
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  useEffect(() => {
    let live = true
    setError('')
    fetchHome()
      .then((x) => {
        if (live) {
          setContent(x)
          setUrl(x.youtube_id ? 'https://www.youtube.com/watch?v=' + x.youtube_id : '')
        }
      })
      .catch((e) => {
        if (live) setError(String(e?.message ?? e))
      })
    return () => {
      live = false
    }
  }, [retry])
  if (!content)
    return (
      <p role={error ? 'alert' : 'status'}>
        {error || 'Chargement de la page générale…'}{' '}
        {error && (
          <button type="button" className="link" onClick={() => setRetry((v) => v + 1)}>
            Réessayer
          </button>
        )}
      </p>
    )
  return (
    <form
      onSubmit={async (e) => {
        e.preventDefault()
        setBusy(true)
        setError('')
        setMessage('')
        try {
          if (!db) throw Error('Supabase non configuré')
          const id = youtubeId(url)
          const { error } = await db.rpc('admin_save_site_home', {
            p_title: content.title,
            p_body: content.body,
            p_youtube_id: id
          })
          if (error) throw error
          await onSaved()
          setMessage('Page générale enregistrée.')
        } catch (e) {
          setError(
            e instanceof Error
              ? e.message
              : typeof e === 'object' && e && 'message' in e
                ? String(e.message)
                : String(e)
          )
        } finally {
          setBusy(false)
        }
      }}
    >
      <h3>Page d’accueil générale</h3>
      <p>Ce contenu est public, même sans compte. Ne publie pas d’informations privées.</p>
      <label>
        Titre
        <input
          required
          maxLength={120}
          value={content.title}
          onChange={(e) => setContent({ ...content, title: e.target.value })}
        />
      </label>
      <label>
        Texte de présentation
        <textarea
          rows={8}
          maxLength={12000}
          value={content.body}
          onChange={(e) => setContent({ ...content, body: e.target.value })}
        />
      </label>
      <label>
        Lien YouTube (facultatif)
        <input
          value={url}
          onChange={(e) => setUrl(e.target.value)}
          placeholder="https://www.youtube.com/watch?v=…"
        />
      </label>
      <button disabled={busy}>Enregistrer la page</button>
      {message && (
        <p role="status" className="notice">
          {message}
        </p>
      )}
      {error && (
        <p role="alert" className="admin-error">
          {error}
        </p>
      )}
    </form>
  )
}
