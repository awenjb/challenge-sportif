import { useEffect, useId, useLayoutEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { medalTooltipPosition } from './medal-tooltip.mjs'
import { Glyph, Progress } from './ui'
import { Medal } from './SuccessMedal'
import { collectMedals } from './success-medals.mjs'

export type Honor = {
  id: string
  activity_date: string
  label: string
  description: string
  scope: 'personal' | 'team'
  icon: string
}
export type SuccessCatalog = {
  id: string
  label: string
  description: string
  scope: 'personal' | 'team'
  icon: string
  frequency: 'once' | 'daily' | 'weekly'
  starts_on: string
  ends_on: string
}
const formatDate = (d: string) =>
  new Intl.DateTimeFormat('fr-CA', {
    day: 'numeric',
    month: 'long',
    year: 'numeric',
    timeZone: 'UTC'
  }).format(new Date(d + 'T12:00:00Z'))

export type SuccessProgress = { value: number; target: number; kind: 'criterion' | 'members' }
export function HonorList({
  rows,
  catalog,
  title = 'Succès',
  progress,
  own = true
}: {
  rows: Honor[]
  catalog: SuccessCatalog[]
  title?: string
  progress?: Record<string, SuccessProgress> | null
  own?: boolean
}) {
  const all = collectMedals(catalog, rows),
    items = own ? all : all.filter((h) => h.count > 0),
    earned = items.filter((h) => h.count > 0).length
  const started = (id: string) => Number(progress?.[id]?.value ?? 0) > 0
  const upcoming = items
    .filter((h) => !h.count && started(h.id))
    .sort(
      (a, b) =>
        progress![b.id].value / progress![b.id].target -
        progress![a.id].value / progress![a.id].target
    )
    .slice(0, 3)
  const medals = items
  const uid = useId(),
    [active, setActive] = useState<{
      id: string
      anchor: HTMLButtonElement
      pinned: boolean
    } | null>(null)
  const tip = useRef<HTMLDivElement>(null)
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const cancelClose = () => {
    if (timer.current !== null) {
      clearTimeout(timer.current)
      timer.current = null
    }
  }
  const close = () => {
    cancelClose()
    setActive(null)
  }
  const leave = (id: string) => {
    cancelClose()
    timer.current = setTimeout(() => {
      setActive((old) => (old?.id === id && !old.pinned ? null : old))
      timer.current = null
    }, 180)
  }
  useEffect(
    () => () => {
      if (timer.current !== null) clearTimeout(timer.current)
    },
    []
  )
  const selected = active ? medals.find((h) => h.id === active.id) : undefined
  useLayoutEffect(() => {
    if (!active || !selected || !tip.current) return
    const node = tip.current,
      anchor = active.anchor
    const update = () => {
      const rect = anchor.getBoundingClientRect(),
        viewport = { width: document.documentElement.clientWidth, height: window.innerHeight }
      if (
        !anchor.isConnected ||
        rect.bottom <= 0 ||
        rect.top >= viewport.height ||
        rect.right <= 0 ||
        rect.left >= viewport.width ||
        !rect.width
      ) {
        setActive(null)
        return
      }
      const size = node.getBoundingClientRect(),
        pos = medalTooltipPosition(rect, size, viewport)
      node.style.left = pos.left + 'px'
      node.style.top = pos.top + 'px'
      node.style.visibility = 'visible'
    }
    const outside = (e: PointerEvent) => {
      if (e.target instanceof Node && !anchor.contains(e.target) && !node.contains(e.target))
        setActive(null)
    }
    const escape = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setActive(null)
    }
    update()
    window.addEventListener('resize', update)
    window.addEventListener('scroll', update, true)
    document.addEventListener('pointerdown', outside)
    document.addEventListener('keydown', escape)
    const observer = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(update) : null
    observer?.observe(node)
    observer?.observe(anchor)
    return () => {
      observer?.disconnect()
      window.removeEventListener('resize', update)
      window.removeEventListener('scroll', update, true)
      document.removeEventListener('pointerdown', outside)
      document.removeEventListener('keydown', escape)
    }
  }, [active, selected?.id, selected?.description, selected?.count, selected?.latest])
  return (
    <details
      className="profile-statistics profile-successes"
      open
      onToggle={(e) => {
        if (!e.currentTarget.open) close()
      }}
    >
      <summary className="profile-statistics-title profile-successes-title">
        <Glyph name="trophy" size={21} />
        <strong>{title}</strong>
        <small className="profile-successes-count">
          {own ? earned + ' / ' + items.length : earned} obtenus
        </small>
        <span aria-hidden="true">⌄</span>
      </summary>
      <div className="profile-statistics-body profile-successes-body">
        {medals.length ? (
          <ul className="medal-collection">
            {medals.map((h) => (
              <li key={h.id} className={'medal-slot' + (h.count ? '' : ' medal-slot-locked')}>
                <button
                  type="button"
                  className="medal-info-trigger"
                  aria-label={h.label}
                  aria-describedby={uid + '-medal-' + h.id}
                  onPointerEnter={(e) => {
                    if (e.pointerType === 'mouse' || e.pointerType === 'pen') {
                      cancelClose()
                      const anchor = e.currentTarget
                      setActive((old) =>
                        old?.id === h.id ? old : { id: h.id, anchor, pinned: false }
                      )
                    }
                  }}
                  onPointerLeave={() => leave(h.id)}
                  onFocus={(e) => {
                    if (e.currentTarget.matches(':focus-visible')) {
                      cancelClose()
                      setActive({ id: h.id, anchor: e.currentTarget, pinned: true })
                    }
                  }}
                  onClick={(e) => {
                    cancelClose()
                    const anchor = e.currentTarget
                    setActive((old) =>
                      old?.id === h.id && old.pinned ? null : { id: h.id, anchor, pinned: true }
                    )
                  }}
                  onBlur={() => {
                    cancelClose()
                    setActive((old) => (old?.id === h.id ? null : old))
                  }}
                >
                  <Medal icon={h.icon} earned={h.count > 0} size={64} showTitle={false} />
                </button>
                <span hidden id={uid + '-medal-' + h.id}>
                  {h.scope === 'team' ? 'Succès d’équipe' : 'Succès personnel'}.{' '}
                  {h.count ? 'Obtenu' : 'Non obtenu'}. {h.description}
                </span>
                <strong>{h.label}</strong>
              </li>
            ))}
          </ul>
        ) : (
          <p className="sub">
            {upcoming.length
              ? 'Aucun succès obtenu pour le moment.'
              : 'Pas encore de succès pour cet événement.'}
          </p>
        )}
        {own && upcoming.length > 0 && (
          <div className="success-progress-list">
            <h4>Succès à obtenir</h4>
            {upcoming.map((h) => {
              const p = progress![h.id]
              return (
                <div className="success-progress-row" key={h.id}>
                  <Medal icon={h.icon} earned={false} size={48} showTitle={false} />
                  <div>
                    <strong>{h.label}</strong>
                    {h.description && <small>{h.description}</small>}
                    <Progress value={p.value} limit={p.target} label={h.label} />
                    <small>
                      {new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(p.value)}{' '}
                      / {p.target}
                      {p.kind === 'members' ? ' membres' : ''}
                    </small>
                  </div>
                </div>
              )
            })}
          </div>
        )}
      </div>
      {active &&
        selected &&
        createPortal(
          <div
            ref={tip}
            role="tooltip"
            className={
              'medal-tooltip medal-tooltip-floating' + (selected.count ? '' : ' is-locked')
            }
            onPointerEnter={cancelClose}
            onPointerLeave={() => leave(selected.id)}
          >
            <strong>{selected.label}</strong>
            <small>{selected.scope === 'team' ? 'Succès d’équipe' : 'Succès personnel'}</small>
            <span className="medal-slot-status">
              {selected.count > 0 ? (
                <>
                  <Glyph name="check" size={13} /> Obtenu
                  {selected.count > 1 ? ' ×' + selected.count : ''}
                </>
              ) : (
                'Non obtenu'
              )}
            </span>
            {selected.description && (
              <small className="medal-description">{selected.description}</small>
            )}
            {selected.latest && (
              <small>
                <time dateTime={selected.latest}>{formatDate(selected.latest)}</time>
              </small>
            )}
          </div>,
          active.anchor.closest('.event-app') ?? document.body
        )}
    </details>
  )
}
