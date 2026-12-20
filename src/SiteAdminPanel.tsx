// Administration de la plateforme : aucun contexte d’édition nécessaire.
import { useEffect, useState } from 'react'
import { Glyph } from './ui'
import { HomeEditor } from './Landing'
import { PrivacyAdmin } from './Privacy'
import { err, rpc, emptyPage, Pager } from './admin-common'
type Account = {
  id: string
  display_name: string
  email: string | null
  created_at: string
  last_sign_in_at: string | null
  suspended: boolean
  is_admin: boolean
  moderated_events?: number
}
type Audit = { id: number; at: string; actor: string; action: string; target: string | null }
type Page<T> = { rows: T[]; total: number }

const tabs = ['Page générale', 'Utilisateurs', 'Confidentialité', 'Journal'] as const
type SiteTab = (typeof tabs)[number]

export default function SiteAdminPanel({
  userId,
  onChange,
  onHomeSaved
}: {
  userId: string
  onChange: () => Promise<void>
  onHomeSaved: () => Promise<void>
}) {
  const [tab, setTab] = useState<SiteTab>('Page générale')
  const [accounts, setAccounts] = useState<Page<Account>>(emptyPage)
  const [audit, setAudit] = useState<Audit[]>([])
  const [query, setQuery] = useState('')
  const [search, setSearch] = useState('')
  const [offset, setOffset] = useState(0)
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState('')
  const [error, E] = useState('')
  const [revision, setRevision] = useState(0)
  useEffect(() => {
    let alive = true
    if (tab === 'Utilisateurs') {
      setAccounts(emptyPage)
      rpc<Page<Account>>('admin_accounts', { p_search: search, p_offset: offset })
        .then((x) => {
          if (alive) setAccounts(x)
        })
        .catch((e) => {
          if (alive) E(err(e))
        })
    }
    return () => {
      alive = false
    }
  }, [tab, search, offset, revision])
  useEffect(() => {
    let alive = true
    if (tab === 'Journal')
      rpc<Audit[]>('admin_audit_recent')
        .then((x) => {
          if (alive) setAudit(x)
        })
        .catch((e) => {
          if (alive) E(err(e))
        })
    return () => {
      alive = false
    }
  }, [tab, revision])
  async function run(fn: () => Promise<unknown>) {
    if (busy) return
    setBusy(true)
    setMessage('')
    E('')
    try {
      await fn()
      setMessage('Modification enregistrée.')
      try {
        await onChange()
      } catch (e) {
        E('Modification enregistrée, mais actualisation incomplète : ' + err(e))
      } finally {
        setRevision((x) => x + 1)
      }
    } catch (e) {
      E(err(e))
    } finally {
      setBusy(false)
    }
  }
  const action = (name: 'set_role' | 'suspend', data: Record<string, unknown>) =>
    run(() => rpc('admin_action', { p_action: name, p_data: data }))
  return (
    <section className="admin-panel">
      <h2 className="section-title section-title-blue">
        <Glyph name="settings" />
        Administration du site
      </h2>
      <nav className="admin-nav" aria-label="Administration du site">
        {tabs.map((name) => (
          <button
            type="button"
            key={name}
            className={tab === name ? 'selected' : ''}
            aria-current={tab === name ? 'page' : undefined}
            onClick={() => {
              setTab(name)
              E('')
              setMessage('')
            }}
          >
            {name}
          </button>
        ))}
      </nav>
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
      {tab === 'Confidentialité' ? (
        <PrivacyAdmin />
      ) : tab === 'Page générale' ? (
        <HomeEditor onSaved={onHomeSaved} />
      ) : tab === 'Utilisateurs' ? (
        <>
          <h3>Comptes utilisateurs ({accounts.total})</h3>
          <form
            className="admin-actions"
            onSubmit={(e) => {
              e.preventDefault()
              setOffset(0)
              setSearch(query)
            }}
          >
            <label>
              Rechercher un nom ou courriel
              <input value={query} onChange={(e) => setQuery(e.target.value)} />
            </label>
            <button>Rechercher</button>
          </form>
          <div className="scroll">
            <table>
              <thead>
                <tr>
                  <th>Nom / courriel</th>
                  <th>Inscription</th>
                  <th>Dernière connexion</th>
                  <th>Rôle</th>
                  <th>État</th>
                  <th>Actions</th>
                </tr>
              </thead>
              <tbody>
                {accounts.rows.map((a) => (
                  <tr key={a.id}>
                    <td>
                      {a.display_name}
                      <br />
                      <small>{a.email}</small>
                    </td>
                    <td>{a.created_at?.slice(0, 10)}</td>
                    <td>{a.last_sign_in_at?.slice(0, 10) ?? '-'}</td>
                    <td>
                      {a.is_admin
                        ? 'Administrateur du site'
                        : Number(a.moderated_events) > 0
                          ? 'Modérateur (' + a.moderated_events + ')'
                          : 'Participant'}
                    </td>
                    <td>{a.suspended ? 'Suspendu' : 'Actif'}</td>
                    <td>
                      {a.id === userId ? (
                        'Ton compte'
                      ) : (
                        <>
                          <button
                            disabled={busy || a.suspended}
                            className="outline"
                            onClick={() => {
                              if (
                                confirm(
                                  (a.is_admin ? 'Retirer' : 'Attribuer') +
                                    ' les droits d’administrateur du site?'
                                )
                              )
                                void action('set_role', { user_id: a.id, value: !a.is_admin })
                            }}
                          >
                            {a.is_admin ? 'Retirer admin' : 'Promouvoir'}
                          </button>
                          <button
                            disabled={busy || a.is_admin}
                            className="outline"
                            onClick={() => {
                              if (
                                confirm(
                                  a.suspended
                                    ? 'Réactiver ce compte?'
                                    : 'Suspendre les accès de ce compte?'
                                )
                              )
                                void action('suspend', { user_id: a.id, value: !a.suspended })
                            }}
                          >
                            {a.suspended ? 'Réactiver' : 'Suspendre'}
                          </button>
                        </>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <Pager offset={offset} total={accounts.total} change={setOffset} />
          <p>
            La suspension bloque l’accès aux challenges et les écritures, pas la connexion Supabase.
            Les données historiques sont conservées.
          </p>
        </>
      ) : (
        <>
          <h3>100 dernières actions administratives</h3>
          <p className="sub">
            Journal de supervision global, incluant les actions sur les événements.
          </p>
          <div className="scroll">
            <table>
              <thead>
                <tr>
                  <th>Date</th>
                  <th>Action</th>
                  <th>Administrateur (ID)</th>
                  <th>Cible</th>
                </tr>
              </thead>
              <tbody>
                {audit.map((a) => (
                  <tr key={a.id}>
                    <td>{new Date(a.at).toLocaleString('fr-CA')}</td>
                    <td>{a.action}</td>
                    <td>{a.actor}</td>
                    <td>{a.target}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}
    </section>
  )
}
