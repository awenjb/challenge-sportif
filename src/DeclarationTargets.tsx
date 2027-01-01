import { useEffect, useRef, useState } from 'react'
import { db } from './supabase'
import { readWithTimeout } from './read-timeout.mjs'
import { defaultTargets, selectedTargets, targetKey, toggleTarget } from './declaration-targets.mjs'
import type { DeclarationDestination } from './declaration-targets.mjs'
import type { Activity } from './app-model'

type Source = {
  userId: string
  eventId: string
  targetId: string
  kind: 'challenge' | 'program'
  date: string
  enabled: boolean
}
type Selection = {
  key: string
  options: DeclarationDestination[]
  selected: string[]
  error: boolean
}

// One request only when another eligible event exists. Ignore responses from
// old sports/dates/users and never block the ordinary single-event declaration.
export function useDeclarationTargets(source: Source) {
  const { userId, eventId, targetId, kind, date, enabled } = source
  const [revision, setRevision] = useState(0)
  const key =
    enabled && userId && targetId
      ? JSON.stringify([userId, eventId, targetId, kind, date, revision])
      : ''
  const [selection, setSelection] = useState<Selection | null>(null)
  const requestId = useRef<{ signature: string; id: string } | null>(null)
  useEffect(() => {
    if (!key || !db) return
    const controller = new AbortController()
    void readWithTimeout(
      db.rpc('my_declaration_targets', {
        p_event: eventId,
        p_target: targetId,
        p_kind: kind,
        p_date: date
      }),
      10000,
      controller.signal
    )
      .then(({ data, error }) => {
        if (error) throw error
        const options = (data ?? []) as DeclarationDestination[]
        if (!controller.signal.aborted)
          setSelection({ key, options, selected: defaultTargets(options), error: false })
      })
      .catch(() => {
        if (!controller.signal.aborted)
          setSelection({ key, options: [], selected: [], error: true })
      })
    return () => controller.abort()
  }, [key, eventId, targetId, kind, date])
  const current = selection?.key === key ? selection : null
  const options = current?.options ?? [],
    selected = current?.selected ?? []
  const loading = !!key && !current
  const toggle = (option: DeclarationDestination, checked: boolean) => {
    setSelection((previous) =>
      previous?.key === key
        ? {
            ...previous,
            selected: toggleTarget(previous.options, previous.selected, option, checked)
          }
        : previous
    )
  }
  async function declare(quantity: number, groupIds: string[] = []) {
    if (!db) throw Error('Connexion indisponible.')
    if (loading) throw Error('Attends la liste des événements.')
    const args = {
      p_event: eventId,
      p_target: targetId,
      p_kind: kind,
      p_date: date,
      p_quantity: quantity,
      p_group_ids: groupIds,
      p_targets: selectedTargets(options, selected)
    }
    const signature = JSON.stringify([userId, args])
    if (requestId.current?.signature !== signature)
      requestId.current = { signature, id: crypto.randomUUID() }
    const { data, error } = await db.rpc('declare_activity_across_events', {
      ...args,
      p_request_id: requestId.current.id
    })
    if (error) {
      // A stale selection needs fresh options; a lost response must retain the request ID.
      if (error.code === '42501' || error.code === '23505') setRevision((v) => v + 1)
      throw error
    }
    if (!data) throw Error('Déclaration indisponible.')
    requestId.current = null
    if (options.length) setRevision((v) => v + 1)
    return data as { activity: Activity | null; count: number }
  }
  return {
    options,
    selected,
    loading,
    error: current?.error ?? false,
    toggle,
    declare,
    retry: () => setRevision((v) => v + 1)
  }
}

export function DeclarationTargets({
  selection,
  originName,
  disabled,
  group
}: {
  selection: ReturnType<typeof useDeclarationTargets>
  originName: string
  disabled: boolean
  group?: boolean
}) {
  if (selection.loading)
    return (
      <p className="sub" role="status">
        Recherche des autres événements…
      </p>
    )
  if (selection.error)
    return (
      <p className="sub" role="status">
        Les autres événements sont indisponibles pour le moment. Tu peux enregistrer ici.{' '}
        <button type="button" className="link" disabled={disabled} onClick={selection.retry}>
          Réessayer
        </button>
      </p>
    )
  if (!selection.options.length) return null
  return (
    <fieldset className="group-field declaration-targets">
      <legend>Ajouter à mes événements</legend>
      <label className="check-label">
        <input type="checkbox" checked disabled /> <span>{originName}</span>
      </label>
      {selection.options.map((option) => (
        <label className="check-label" key={targetKey(option)}>
          <input
            type="checkbox"
            checked={selection.selected.includes(targetKey(option))}
            disabled={disabled}
            onChange={(e) => selection.toggle(option, e.target.checked)}
          />
          <span>
            {option.event_name}
            {option.kind === 'program' && <small> · {option.title}</small>}
          </span>
        </label>
      ))}
      {group && selection.selected.length > 0 && (
        <p className="sub">Les coéquipiers sélectionnés restent associés à cet événement.</p>
      )}
    </fieldset>
  )
}
