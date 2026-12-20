// Préférences de visibilité, données personnelles et politique de confidentialité.
import { formatDateRange } from './portal-utils.mjs'
import { useEffect, useState } from 'react'
import { db } from './supabase'
import { Status } from './ui'
import { readWithTimeout } from './read-timeout.mjs'
type Settings = {
  organization: string
  contact_title: string
  contact_email: string
  hosting_region: string
  retention_policy: string
  updated_at?: string
}
const empty: Settings = {
  organization: '',
  contact_title: '',
  contact_email: '',
  hosting_region: '',
  retention_policy: ''
}
type Request = { id: string; name: string; email: string; requested_at: string; is_admin: boolean }
const err = (e: unknown) =>
  e instanceof Error
    ? e.message
    : typeof e === 'object' && e && 'message' in e
      ? String(e.message)
      : String(e)
async function rpc<T>(name: string, args: Record<string, unknown> = {}): Promise<T> {
  if (!db) throw Error('Supabase non configuré')
  const { data, error } = await db.rpc(name, args)
  if (error) throw error
  return data as T
}
const date = (d: string) => new Date(d).toLocaleString('fr-CA', { timeZone: 'America/Toronto' })
const configured = (s: Settings) =>
  [s.organization, s.contact_title, s.contact_email, s.hosting_region, s.retention_policy].every(
    (x) => x.trim()
  )
export function PrivacyPolicy({ onBack }: { onBack: () => void }) {
  const [settings, setSettings] = useState<Settings>(empty)
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(!!db)
  useEffect(() => {
    let live = true
    if (db)
      rpc<Settings>('get_privacy_settings')
        .then((x) => {
          if (live && x) setSettings(x)
        })
        .catch((e) => {
          if (live) setError(err(e))
        })
        .finally(() => {
          if (live) setLoading(false)
        })
    return () => {
      live = false
    }
  }, [])
  return (
    <section className="privacy-page">
      <button type="button" className="link" onClick={onBack}>
        ← Retour
      </button>
      <h1>Politique de confidentialité</h1>
      <p>
        ZeChallenge sportif est un projet étudiant indépendant, géré à titre individuel. Voici
        comment tes données sont utilisées.
      </p>
      {loading ? (
        <p>Chargement des informations…</p>
      ) : error ? (
        <p role="alert" className="admin-error">
          Informations de confidentialité indisponibles.
        </p>
      ) : (
        !configured(settings) && (
          <p className="notice">Certaines informations de confidentialité restent à préciser.</p>
        )
      )}
      <h2>Quelles données sont collectées?</h2>
      <p>
        Ton nom de compte et les noms personnalisés par événement, ton courriel, tes informations de
        connexion, tes inscriptions, ton équipe, tes activités sportives (dates, heures de saisie
        lorsqu’elles sont disponibles, sports, quantités et coéquipiers), tes points, tes bonus et
        tes succès. Ces données servent à gérer ton compte, les challenges, les classements et la
        sécurité du site. Le fil Actualité montre aux participants inscrits au même événement les
        activités sportives autorisées par tes réglages, les succès et les récompenses collectives
        visibles, y compris l’heure de saisie lorsqu’elle est connue. Tes réactions sont
        enregistrées; seuls leur nombre par type et ta propre réaction sont affichés.
      </p>
      <p>
        Le site ne demande pas ta position GPS, tes données cardiaques, tes coordonnées bancaires ni
        ton adresse postale.
      </p>
      <h2>Qui peut voir tes données?</h2>
      <ul>
        <li>
          Les personnes connectées peuvent voir ton nom affiché et tes résultats dans les
          classements des événements publics répertoriés qui autorisent cette consultation. Les
          résultats des événements privés ou non répertoriés sont réservés aux inscrits et
          gestionnaires.
        </li>
        <li>
          Les participants inscrits à la même édition peuvent consulter ton profil, tes points et
          tes succès. Dans ton profil, tu peux limiter la visibilité de tes activités à ton équipe
          ou à toi-même. Par défaut, elles sont visibles par les participants de l’événement.
        </li>
        <li>
          Toi et tes coéquipiers avez accès à tes statistiques et au détail de tes bonus lorsque tes
          paramètres de confidentialité le permettent. Tes bilans personnels sont réservés à ton
          compte. Les résultats agrégés, classements et succès obtenus restent visibles selon les
          droits d’accès à l’événement.
        </li>
        <li>
          Le responsable du site a accès aux informations nécessaires à sa gestion, y compris ton
          courriel. Les modérateurs ont accès aux données sportives de leurs événements uniquement,
          et aux exports si cette permission leur est attribuée, sans accès aux courriels.
        </li>
      </ul>
      <p>
        Dans un programme d’entraînement, tes déclarations de séances et quantités sont enregistrées
        séparément. Les autres inscrits ne voient que ton assiduité et le nombre de séances
        réalisées si le classement est activé. Les gestionnaires peuvent consulter ces résultats;
        seuls ceux autorisés à exporter les données peuvent télécharger les déclarations
        individuelles.
      </p>
      <p>Les profils et classements ne sont pas accessibles sans compte actif.</p>
      <h2>Où sont stockées tes données?</h2>
      <p style={{ whiteSpace: 'pre-line' }}>
        {settings.hosting_region ||
          'Le site utilise GitHub Pages pour son hébergement et Supabase pour les comptes et la base de données. Ces services peuvent traiter certaines données en dehors du Québec ou du Canada.'}
      </p>
      <p>
        Ces prestataires peuvent traiter ton adresse IP et des informations de connexion. Ton
        navigateur conserve ta session et tes préférences. Si tu regardes une vidéo intégrée,
        YouTube peut également recevoir des informations techniques.
      </p>
      <h2>Combien de temps sont-elles conservées?</h2>
      <p style={{ whiteSpace: 'pre-line' }}>
        {settings.retention_policy ||
          'Les données sont conservées pour gérer ton compte et les challenges, et permettre la consultation des résultats des anciennes éditions. Les règles de conservation détaillées restent à préciser.'}
      </p>
      <h2>Quels sont tes droits?</h2>
      <p>
        Depuis Mon compte, tu peux télécharger tes données ou demander la suppression de ton compte.
        Tu peux modifier ton nom de compte et personnaliser ton nom dans chaque événement, ainsi que
        corriger tes activités lorsque les règles du challenge le permettent.
      </p>
      <p>
        La suppression est traitée par le responsable du site. Elle retire ton compte et tes données
        sportives de la base active et peut modifier les résultats collectifs. Certaines copies
        peuvent subsister temporairement dans les sauvegardes et les journaux techniques; les
        exports déjà téléchargés sont gérés séparément.
      </p>
      <h2>Une question sur tes données?</h2>
      <p>
        Pour demander une correction, signaler un problème ou exercer tes droits, contacte le
        responsable du site.
      </p>
      <p>
        {settings.organization || 'Nom du responsable à préciser.'}
        <br />
        {settings.contact_title || 'Responsable du site'}
        {settings.contact_email && (
          <>
            <br />
            <span style={{ overflowWrap: 'anywhere' }}>Contact : {settings.contact_email}</span>
          </>
        )}
      </p>
      {settings.updated_at && (
        <small>Informations mises à jour le {date(settings.updated_at)}</small>
      )}
    </section>
  )
}
type AccountEdition = {
  id: string
  name: string
  starts_on: string
  ends_on: string
  status: string
  archived: boolean
  team: string | null
  display_name: string
}
export function AccountPrivacy({
  email,
  accountName,
  onRenamed,
  onBack,
  onPolicy,
  onEdition,
  suspended
}: {
  email: string
  accountName: string
  onRenamed: (name: string) => void
  onBack: () => void
  onPolicy: () => void
  onEdition: (id: string) => void
  suspended: boolean
}) {
  const [requested, setRequested] = useState<string | null>(null)
  const [loaded, setLoaded] = useState(false)
  const [retry, setRetry] = useState(0)
  const [loading, L] = useState(true)
  const [busy, setBusy] = useState(false)
  const [error, E] = useState('')
  const [message, setMessage] = useState('')
  const [confirmation, setConfirmation] = useState('')
  const [name, setName] = useState(accountName)
  const [editions, setEditions] = useState<AccountEdition[]>([])
  useEffect(() => setName(accountName), [accountName])
  useEffect(() => {
    const controller = new AbortController()
    L(true)
    setLoaded(false)
    E('')
    setEditions([])
    void (async () => {
      try {
        if (!db) throw Error('Supabase non configuré')
        const { data, error } = await readWithTimeout(
          db.rpc('my_account_overview'),
          20000,
          controller.signal
        )
        if (error) throw error
        if (!data) throw Error('Compte indisponible')
        if (!controller.signal.aborted) {
          setRequested(data.deletion_requested_at)
          setEditions(data.editions ?? [])
          setLoaded(true)
        }
      } catch (e) {
        if (!controller.signal.aborted) E(err(e))
      } finally {
        if (!controller.signal.aborted) L(false)
      }
    })()
    return () => controller.abort()
  }, [retry])
  async function run(fn: () => Promise<void>) {
    setBusy(true)
    E('')
    setMessage('')
    try {
      await fn()
    } catch (e) {
      E(err(e))
    } finally {
      setBusy(false)
    }
  }
  async function exportData() {
    const data = await rpc<unknown>('export_my_data')
    if (!data) throw Error('Export non accessible')
    const blob = new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }),
      url = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = url
    a.download = 'zechallenge-mes-donnees.json'
    document.body.append(a)
    a.click()
    a.remove()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
    setMessage('Export préparé. Conserve ce fichier en lieu sûr.')
  }
  return (
    <section className="privacy-page">
      <button type="button" className="link" onClick={onBack}>
        ← Retour
      </button>
      <h1>Mon compte et mes données</h1>
      <p>{email}</p>
      <button type="button" className="link" onClick={onPolicy}>
        Lire la politique de confidentialité
      </button>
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
      <div className="admin-block">
        <h2>Nom de compte</h2>
        <p>Nom utilisé par défaut dans les événements. Les noms personnalisés restent inchangés.</p>
        <form
          onSubmit={(e) => {
            e.preventDefault()
            if (busy || !name.trim()) return
            void run(async () => {
              const updated = await rpc<string>('rename_my_profile', { p_name: name })
              setName(updated)
              onRenamed(updated)
              setMessage('Nom de compte enregistré.')
            })
          }}
        >
          <label>
            Nom affiché
            <input
              required
              maxLength={60}
              value={name}
              onChange={(e) => setName(e.target.value)}
              disabled={busy}
            />
          </label>
          <button disabled={busy || !name.trim() || name.trim() === accountName}>
            Enregistrer
          </button>
        </form>
      </div>
      <div className="admin-block">
        <h2>Mes événements{loaded ? ' (' + editions.length + ')' : ''}</h2>
        {loading ? (
          <p role="status">Chargement des inscriptions…</p>
        ) : !loaded ? (
          <button type="button" className="outline" onClick={() => setRetry((v) => v + 1)}>
            Réessayer
          </button>
        ) : !editions.length ? (
          <p className="sub">Tu ne participes encore à aucun événement.</p>
        ) : (
          <ul className="account-editions">
            {editions.map((e) => (
              <li key={e.id}>
                <div>
                  <div className="account-edition-heading">
                    <strong>{e.name}</strong>
                    <Status status={e.status} archived={e.archived} />
                  </div>
                  <small>{formatDateRange(e.starts_on, e.ends_on)}</small>
                  <small>
                    {e.team ?? 'Sans équipe'} · {e.display_name}
                  </small>
                </div>
                {!suspended && (
                  <button type="button" className="outline" onClick={() => onEdition(e.id)}>
                    Ouvrir
                  </button>
                )}
              </li>
            ))}
          </ul>
        )}
      </div>
      <div className="admin-block">
        <h2>Télécharger mes données</h2>
        <p>
          Reçois un fichier JSON contenant tes informations de compte, inscriptions, activités,
          bonus, succès et réactions sur toutes les éditions. Aucun mot de passe ni jeton de
          connexion n’est inclus.
        </p>
        <button disabled={busy} onClick={() => void run(exportData)}>
          Télécharger mes données
        </button>
      </div>
      <div className="admin-block">
        <h2>Supprimer mon compte</h2>
        <p>
          La suppression définitive entraîne la perte de tes activités, bonus, inscriptions et
          résultats. Elle peut modifier les scores de ton équipe et les bonus de groupe associés.
          Télécharge tes données avant de demander la suppression.
        </p>
        {loading ? (
          <p>Chargement…</p>
        ) : !loaded ? (
          <button
            className="outline"
            type="button"
            disabled={busy}
            onClick={() => setRetry((v) => v + 1)}
          >
            Réessayer
          </button>
        ) : requested ? (
          <>
            <p className="notice">
              Demande enregistrée le {date(requested)}. La suppression définitive sera effectuée
              après traitement de la demande par le responsable du site.
            </p>
            <button
              className="outline"
              disabled={busy}
              onClick={() =>
                void run(async () => {
                  await rpc('cancel_my_account_deletion')
                  setRequested(null)
                  setMessage('Demande annulée.')
                })
              }
            >
              Annuler la demande
            </button>
          </>
        ) : (
          <form
            onSubmit={(e) => {
              e.preventDefault()
              if (
                !loaded ||
                confirmation !== 'SUPPRIMER' ||
                busy ||
                !confirm('Confirmer la demande de suppression définitive du compte?')
              )
                return
              void run(async () => {
                setRequested(
                  await rpc<string>('request_my_account_deletion', { p_confirmation: confirmation })
                )
                setConfirmation('')
                setMessage('Demande de suppression enregistrée.')
              })
            }}
          >
            <label>
              Écris SUPPRIMER pour confirmer
              <input
                value={confirmation}
                onChange={(e) => setConfirmation(e.target.value)}
                autoComplete="off"
              />
            </label>
            <button className="outline" disabled={busy || confirmation !== 'SUPPRIMER'}>
              Demander la suppression
            </button>
          </form>
        )}
      </div>
    </section>
  )
}
export function PrivacyAdmin() {
  const [settings, S] = useState<Settings>(empty)
  const [requests, setRequests] = useState<Request[]>([])
  const [busy, B] = useState(false)
  const [loading, L] = useState(true)
  const [error, E] = useState('')
  const [message, M] = useState('')
  async function load() {
    L(true)
    E('')
    try {
      const [s, r] = await Promise.all([
        rpc<Settings>('get_privacy_settings'),
        rpc<Request[]>('admin_deletion_requests')
      ])
      S(s)
      setRequests(r)
    } catch (e) {
      E(err(e))
    } finally {
      L(false)
    }
  }
  useEffect(() => {
    void load()
  }, [])
  const field = (key: keyof Settings, value: string) => S((old) => ({ ...old, [key]: value }))
  return (
    <>
      <h3>Confidentialité</h3>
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
      {!configured(settings) && !loading && (
        <p className="notice">
          Complète ces informations avant le déploiement public de la politique.
        </p>
      )}
      <form
        className="admin-block"
        onSubmit={(e) => {
          e.preventDefault()
          B(true)
          E('')
          M('')
          rpc('admin_save_privacy_settings', {
            p_organization: settings.organization,
            p_contact_title: settings.contact_title,
            p_contact_email: settings.contact_email,
            p_hosting_region: settings.hosting_region,
            p_retention_policy: settings.retention_policy
          })
            .then(() => M('Politique mise à jour.'))
            .catch((e) => E(err(e)))
            .finally(() => B(false))
        }}
      >
        <h3>Informations publiques</h3>
        <label>
          Nom public du responsable du site
          <input
            required
            maxLength={200}
            value={settings.organization}
            onChange={(e) => field('organization', e.target.value)}
            disabled={loading || busy}
          />
        </label>
        <label>
          Titre du responsable
          <input
            required
            maxLength={150}
            value={settings.contact_title}
            onChange={(e) => field('contact_title', e.target.value)}
            disabled={loading || busy}
          />
        </label>
        <label>
          Contact
          <input
            required
            type="text"
            maxLength={254}
            placeholder="Moyen de contact public"
            value={settings.contact_email}
            onChange={(e) => field('contact_email', e.target.value)}
            disabled={loading || busy}
          />
          <small>Indique un moyen de contact permettant de joindre le responsable du site.</small>
        </label>
        <label>
          Hébergement et transferts éventuels
          <textarea
            required
            maxLength={300}
            value={settings.hosting_region}
            onChange={(e) => field('hosting_region', e.target.value)}
            disabled={loading || busy}
          />
        </label>
        <label>
          Durées et règles de conservation
          <textarea
            required
            maxLength={4000}
            value={settings.retention_policy}
            onChange={(e) => field('retention_policy', e.target.value)}
            disabled={loading || busy}
          />
        </label>
        <button disabled={loading || busy}>Enregistrer</button>
      </form>
      <h3>Demandes de suppression ({requests.length})</h3>
      <button
        className="outline"
        type="button"
        disabled={loading || busy}
        onClick={() => void load()}
      >
        Actualiser
      </button>
      <p>
        Les demandes sont traitées dans Supabase → Authentication → Users, après vérification de
        l’identité du demandeur, de sa confirmation et de l’identifiant du compte dans le projet
        concerné. La suppression définitive entraîne le retrait automatique de la demande. La
        suppression du compte administrateur principal nécessite un transfert préalable de la
        gestion du site.
      </p>
      {requests.map((r) => (
        <article key={r.id} className="admin-block">
          <strong>{r.name}</strong>
          <p>
            {r.email} · {date(r.requested_at)}
          </p>
          <small>ID : {r.id}</small>
          {r.is_admin && (
            <p className="notice">
              Avant de supprimer ce compte, transfère les responsabilités d’administration.
            </p>
          )}
          <button
            className="outline"
            type="button"
            onClick={() =>
              void navigator.clipboard
                .writeText(r.id)
                .then(() => M('Identifiant copié.'))
                .catch((e) => E(err(e)))
            }
          >
            Copier l’identifiant
          </button>
        </article>
      ))}
      {!requests.length && !loading && <p>Aucune demande en attente.</p>}
    </>
  )
}
