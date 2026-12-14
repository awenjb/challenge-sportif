// Composer et exporter le bilan de fin d’édition sans envoyer de données au serveur.
import { useId, useRef, useState } from 'react'
import type { RefObject } from 'react'
import { BrandBolt, SportIcon } from './ui'
import { Medal, MedalSymbol } from './SuccessMedal'
import { decodeMedal } from './success-medals.mjs'
import { formatEventDates } from './portal-utils.mjs'
import {
  recapSharePalette,
  recapShareLayout,
  recapShareNumber,
  recapShareRank,
  recapShareFavorite,
  recapShareMedals,
  recapShareLines,
  recapShareFilename
} from './recap-share-utils.mjs'
import type { ShareFormat, ShareSport, ShareMedal } from './recap-share-utils.mjs'

export type ShareEvent = {
  id: string
  name: string
  starts_on: string
  ends_on: string
  visual_theme?: string
  emblem?: string
  motto?: string
  access_mode?: 'public' | 'private'
}
export type ShareRecap = {
  name: string
  starts_on: string
  ends_on: string
  points: number
  rank: number | null
  participant_count: number
  activities: number
  active_days: number
  elapsed_days: number
  sports_count: number
  success_count: number
  sports: ShareSport[]
  medals: ShareMedal[]
}
const font = 'Arial, Helvetica, sans-serif'
const fmt = recapShareNumber

// Constrain even very long names and large numbers to their allotted space.
function Text({
  value,
  x,
  y,
  size = 32,
  weight = 500,
  fill = '#fff',
  width = 900,
  anchor = 'start'
}: {
  value: string
  x: number
  y: number
  size?: number
  weight?: number
  fill?: string
  width?: number
  anchor?: 'start' | 'middle' | 'end'
}) {
  const estimated =
    Array.from(value).reduce(
      (sum, char) => sum + (/[MW@%]/.test(char) ? 0.9 : /[ilI1 .,:']/.test(char) ? 0.32 : 0.65),
      0
    ) * size
  const adjusted = Math.max(20, Math.min(size, Math.floor((size * width) / Math.max(1, estimated))))
  return (
    <text
      x={x}
      y={y}
      fontFamily={font}
      fontWeight={weight}
      fontSize={adjusted}
      fill={fill}
      textAnchor={anchor}
      {...((estimated * adjusted) / size > width
        ? { textLength: width, lengthAdjust: 'spacingAndGlyphs' as const }
        : {})}
    >
      {value}
    </text>
  )
}
function Metric({
  x,
  y,
  w,
  h,
  label,
  value,
  accent
}: {
  x: number
  y: number
  w: number
  h: number
  label: string
  value: string
  accent: string
}) {
  return (
    <g>
      <rect
        x={x}
        y={y}
        width={w}
        height={h}
        rx={23}
        fill="#ffffff"
        fillOpacity=".10"
        stroke="#ffffff"
        strokeOpacity=".19"
      />
      <Text
        value={value}
        x={x + 27}
        y={y + h * 0.55}
        size={h > 130 ? 60 : 40}
        weight={800}
        width={w - 54}
      />
      <Text
        value={label}
        x={x + 27}
        y={y + h * 0.82}
        size={h > 130 ? 30 : 23}
        fill={accent}
        width={w - 54}
      />
    </g>
  )
}

// Explicit SVG colours keep the medals identical in the preview and PNG.
const medalColors: Record<string, [string, string, string]> = {
  bronze: ['#f4e3d5', '#b77b53', '#814a2b'],
  silver: ['#e5ebef', '#8b9eaa', '#4c6274'],
  gold: ['#fff0bf', '#d1a142', '#855e12'],
  sapphire: ['#dcecff', '#6396d3', '#245a9c'],
  ruby: ['#fce2e6', '#d76b7d', '#a53246'],
  emerald: ['#dcf3e5', '#53a97b', '#166c49'],
  amethyst: ['#eee2fa', '#a989cf', '#7046a2'],
  'rose-quartz': ['#fce1ef', '#d483af', '#a83d74']
}
function PosterMedal({
  medal,
  x,
  y,
  story,
  accent,
  background
}: {
  medal: ShareMedal
  x: number
  y: number
  story: boolean
  accent: string
  background: string
}) {
  const [fill, edge, ink] = medalColors[decodeMedal(medal.icon).finish] ?? [
    accent,
    accent,
    background
  ]
  const r = story ? 43 : 29,
    size = story ? 48 : 34
  return (
    <g transform={'translate(' + x + ' ' + y + ')'}>
      <circle r={r} fill={fill} stroke={edge} strokeWidth={3} />
      <circle r={r - 6} fill="none" stroke={ink} strokeOpacity=".32" strokeWidth="1.5" />
      <g color={ink} transform={'translate(' + -size / 2 + ' ' + -size / 2 + ')'}>
        <MedalSymbol icon={medal.icon} size={size} />
      </g>
      {recapShareLines(medal.label, 22, 2).map((line, i) => (
        <Text
          key={i}
          value={line}
          x={0}
          y={(story ? 65 : 52) + i * (story ? 28 : 23)}
          size={story ? 25 : 21}
          weight={650}
          anchor="middle"
          width={218}
        />
      ))}
    </g>
  )
}
function Poster({
  event,
  data,
  format,
  name,
  showRank,
  selectedIds,
  svgRef
}: {
  event: ShareEvent
  data: ShareRecap
  format: ShareFormat
  name: string
  showRank: boolean
  selectedIds?: string[]
  svgRef: RefObject<SVGSVGElement | null>
}) {
  const gradientId = 'recap' + useId().replace(/[^a-zA-Z0-9_-]/g, '')
  const l = recapShareLayout(format),
    story = format === 'story',
    p = recapSharePalette(event.visual_theme),
    rank = showRank ? recapShareRank(data.rank, data.participant_count) : ''
  const favorite = recapShareFavorite(data.sports),
    title = recapShareLines(data.name || event.name, 30, 2)
  const motto = recapShareLines(event.motto?.trim() || 'Chaque effort compte.', 51, 2)
  const m = 64,
    w = 952,
    gap = 16,
    half = (w - gap) / 2
  const metrics = [
    { label: 'Activités', value: fmt(data.activities) },
    { label: 'Jours actifs', value: fmt(data.active_days) + ' / ' + fmt(data.elapsed_days) },
    { label: 'Sports pratiqués', value: fmt(data.sports_count) },
    { label: 'Succès obtenus', value: fmt(data.success_count) }
  ]
  const heroValueY = l.hero + (story ? 132 : 91)
  const medals = recapShareMedals(data.medals, format, selectedIds)
  return (
    <svg
      ref={svgRef}
      className="recap-share-poster"
      xmlns="http://www.w3.org/2000/svg"
      width={l.width}
      height={l.height}
      viewBox={'0 0 ' + l.width + ' ' + l.height}
      role="img"
      aria-label="Aperçu du bilan sportif partageable"
    >
      <defs>
        <linearGradient id={gradientId} x1="0" y1="0" x2="1" y2="1">
          <stop stopColor={p.background} />
          <stop offset="1" stopColor={p.end} />
        </linearGradient>
      </defs>
      <rect width={l.width} height={l.height} fill={'url(#' + gradientId + ')'} />
      <g fill="none" stroke={p.accent} strokeOpacity=".13" strokeWidth="3">
        <circle cx="1090" cy="0" r="355" />
        <circle cx="1090" cy="0" r="300" />
        <circle cx="1090" cy="0" r="245" />
        {story && (
          <>
            <path d="M0 1795L1080 1510M0 1840L1080 1555M0 1885L1080 1600" />
          </>
        )}
      </g>
      <g transform={'translate(' + m + ' ' + l.header + ')'} color={p.background}>
        <rect width="64" height="64" rx="17" fill={p.accent} />
        <g transform="translate(8 8)">
          <BrandBolt size={48} />
        </g>
      </g>
      <Text
        value="ZeChallenge sportif"
        x={m + 82}
        y={l.header + 43}
        size={38}
        weight={800}
        width={690}
      />
      <Text value="MON BILAN D’ÉDITION" x={m} y={l.label} size={28} weight={750} fill={p.accent} />
      <g transform={'translate(892 ' + (l.title - 65) + ')'} color={p.background}>
        <circle cx="60" cy="60" r="58" fill={p.accent} />
        <circle
          cx="60"
          cy="60"
          r="49"
          fill="none"
          stroke={p.background}
          strokeOpacity=".3"
          strokeWidth="2"
        />
        <g transform="translate(26 26)">
          <MedalSymbol icon={event.emblem ?? 'trophy:neutral'} size={68} />
        </g>
      </g>
      {title.map((line, i) => (
        <Text
          key={i}
          value={line}
          x={m}
          y={l.title + i * (story ? 76 : 57)}
          size={story ? 70 : 54}
          weight={800}
          width={790}
        />
      ))}
      <Text
        value={formatEventDates(data.starts_on, data.ends_on)}
        x={m}
        y={l.date}
        size={story ? 35 : 27}
        fill={p.accent}
      />
      {name && (
        <Text value={name} x={m} y={l.name} size={story ? 33 : 26} weight={700} width={930} />
      )}
      <rect x={m} y={l.hero} width={w} height={l.heroH} rx={30} fill={p.accent} />
      <Text
        value="TOTAL DES POINTS"
        x={m + 32}
        y={l.hero + (story ? 46 : 31)}
        size={story ? 32 : 25}
        fill={p.background}
        weight={750}
      />
      <Text
        value={fmt(data.points) + ' pts'}
        x={m + 32}
        y={heroValueY}
        size={story ? 93 : 65}
        weight={850}
        fill={p.background}
        width={w - 64}
      />
      {rank && (
        <Text
          value={rank}
          x={m + 32}
          y={l.hero + l.heroH - (story ? 28 : 17)}
          size={story ? 32 : 26}
          weight={650}
          fill={p.background}
          width={w - 64}
        />
      )}
      {metrics.map((metric, i) => (
        <Metric
          key={metric.label}
          x={m + (i % 2) * (half + gap)}
          y={l.metrics + Math.floor(i / 2) * (l.metricH + gap)}
          w={half}
          h={l.metricH}
          accent={p.accent}
          {...metric}
        />
      ))}
      <rect
        x={m}
        y={l.favorite}
        width={w}
        height={l.favoriteH}
        rx={24}
        fill="#ffffff"
        fillOpacity=".10"
        stroke="#ffffff"
        strokeOpacity=".19"
      />
      {favorite ? (
        <g>
          <g
            transform={'translate(' + (m + 28) + ' ' + (l.favorite + (story ? 39 : 23)) + ')'}
            color={p.accent}
          >
            <g transform={'scale(' + (story ? 3.8 : 2.5) + ')'}>
              <SportIcon label={favorite.label} />
            </g>
          </g>
          <Text
            value="MON SPORT FAVORI · PAR POINTS"
            x={m + (story ? 155 : 115)}
            y={l.favorite + (story ? 40 : 25)}
            size={story ? 26 : 21}
            fill={p.accent}
            weight={700}
            width={w - 180}
          />
          <Text
            value={favorite.label}
            x={m + (story ? 155 : 115)}
            y={l.favorite + (story ? 87 : 58)}
            size={story ? 47 : 33}
            weight={800}
            width={w - 180}
          />
          <Text
            value={
              fmt(favorite.quantity) + ' ' + favorite.unit + ' · ' + fmt(favorite.points) + ' pts'
            }
            x={m + (story ? 155 : 115)}
            y={l.favorite + (story ? 127 : 84)}
            size={story ? 30 : 22}
            fill={p.accent}
            width={w - 180}
          />
        </g>
      ) : (
        <g>
          <Text
            value="MON SPORT FAVORI"
            x={m + 30}
            y={l.favorite + (story ? 45 : 31)}
            size={story ? 28 : 23}
            fill={p.accent}
          />
          <Text
            value="Aucun sport déclaré"
            x={m + 30}
            y={l.favorite + (story ? 113 : 75)}
            size={story ? 46 : 37}
            weight={700}
          />
        </g>
      )}
      <Text
        value="MES SUCCÈS"
        x={m}
        y={l.medals + (story ? 30 : 25)}
        size={story ? 30 : 23}
        weight={750}
        fill={p.accent}
      />
      {medals.remaining > 0 && (
        <Text
          value={
            '+' +
            fmt(medals.remaining) +
            ' autre' +
            (medals.remaining === 1 ? ' succès' : 's succès')
          }
          x={m + w}
          y={l.medals + (story ? 30 : 25)}
          size={story ? 26 : 22}
          anchor="end"
          fill={p.accent}
          width={400}
        />
      )}
      {medals.visible.length ? (
        medals.visible.map((medal, i) => {
          const row = Math.floor(i / 4),
            count = Math.min(4, medals.visible.length - row * 4)
          return (
            <PosterMedal
              key={medal.id}
              medal={medal}
              x={m + w / 2 + (((i % 4) - (count - 1) / 2) * w) / 4}
              y={l.medals + (story ? 92 : 68) + row * 142}
              story={story}
              accent={p.accent}
              background={p.background}
            />
          )
        })
      ) : (
        <Text
          value={medals.total ? 'Aucun succès sélectionné' : 'Aucun succès obtenu'}
          x={540}
          y={l.medals + (story ? 110 : 88)}
          anchor="middle"
          size={story ? 32 : 25}
          fill={p.accent}
        />
      )}
      <path
        d={'M' + m + ' ' + (l.footer - 34) + 'H' + (m + w)}
        stroke={p.accent}
        strokeOpacity=".35"
        strokeWidth="2"
      />
      {motto.map((line, i) => (
        <Text
          key={i}
          value={line}
          x={540}
          y={l.footer + i * (story ? 42 : 32)}
          anchor="middle"
          size={story ? 35 : 27}
          weight={700}
          fill={p.accent}
          width={w}
        />
      ))}
    </svg>
  )
}

// Serialize the exact on-screen SVG, then rasterize locally. No remote assets,
// no HTML capture library, no upload or public URL.
async function exportPoster(svg: SVGSVGElement, filename: string, format: ShareFormat) {
  const { width, height } = recapShareLayout(format)
  const source = new XMLSerializer().serializeToString(svg)
  const svgUrl = URL.createObjectURL(new Blob([source], { type: 'image/svg+xml;charset=utf-8' }))
  try {
    const image = new Image()
    await new Promise<void>((resolve, reject) => {
      image.onload = () => resolve()
      image.onerror = () => reject(Error('Impossible de générer l’image.'))
      image.src = svgUrl
    })
    const canvas = document.createElement('canvas')
    canvas.width = width
    canvas.height = height
    const context = canvas.getContext('2d')
    if (!context) throw Error('La génération d’images n’est pas disponible sur ce navigateur.')
    context.drawImage(image, 0, 0, width, height)
    const blob = await new Promise<Blob>((resolve, reject) =>
      canvas.toBlob(
        (value) => (value ? resolve(value) : reject(Error('Impossible de générer le PNG.'))),
        'image/png'
      )
    )
    const pngUrl = URL.createObjectURL(blob)
    const link = document.createElement('a')
    link.href = pngUrl
    link.download = filename
    document.body.appendChild(link)
    link.click()
    link.remove()
    window.setTimeout(() => URL.revokeObjectURL(pngUrl), 10000)
  } finally {
    URL.revokeObjectURL(svgUrl)
  }
}

export default function ShareableRecap({
  event,
  data,
  participantName = ''
}: {
  event: ShareEvent
  data: ShareRecap
  participantName?: string
}) {
  const [open, setOpen] = useState(false)
  const [format, setFormat] = useState<ShareFormat>('square')
  const [showName, setShowName] = useState(false)
  const [name, setName] = useState(participantName.slice(0, 60))
  const [showRank, setShowRank] = useState(true)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [selections, setSelections] = useState<Partial<Record<ShareFormat, string[]>>>({})
  const medals = recapShareMedals(data.medals, format, selections[format])
  function toggleMedal(id: string, checked: boolean) {
    const ids = medals.visible.map((m) => m.id)
    setSelections((old) => ({
      ...old,
      [format]: checked ? [...ids, id] : ids.filter((value) => value !== id)
    }))
  }
  const ref = useRef<SVGSVGElement>(null)
  const saving = useRef(false)
  async function download() {
    if (!ref.current || saving.current) return
    saving.current = true
    setBusy(true)
    setError('')
    try {
      await exportPoster(ref.current, recapShareFilename(data.name || event.name, format), format)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Impossible de télécharger le bilan.')
    } finally {
      saving.current = false
      setBusy(false)
    }
  }
  return (
    <div className="recap-share">
      <button
        type="button"
        className="outline recap-share-toggle"
        aria-expanded={open}
        onClick={() => setOpen((v) => !v)}
      >
        {open ? 'Fermer le bilan partageable' : 'Partager mon bilan'}
      </button>
      {open && (
        <div className="recap-share-editor">
          <h4>Personnaliser mon bilan</h4>
          <p className="sub">
            Choisis ce qui apparaîtra sur l’image. Elle est générée sur ton appareil, sans
            publication automatique.
          </p>
          {event.access_mode === 'private' && (
            <p className="sub">
              Cet événement est privé. L’image affiche son nom : partage-la uniquement si tu le
              souhaites.
            </p>
          )}
          <div className="recap-share-formats" role="group" aria-label="Format de l’image">
            <button
              type="button"
              className="outline"
              aria-pressed={format === 'square'}
              disabled={busy}
              onClick={() => setFormat('square')}
            >
              Carré · 1080 × 1080
            </button>
            <button
              type="button"
              className="outline"
              aria-pressed={format === 'story'}
              disabled={busy}
              onClick={() => setFormat('story')}
            >
              Story · 1080 × 1920
            </button>
          </div>
          <div className="recap-share-options">
            <label className="check-label">
              <input
                type="checkbox"
                checked={showRank}
                disabled={busy || data.rank == null}
                onChange={(e) => setShowRank(e.target.checked)}
              />{' '}
              Afficher mon classement
            </label>
            <label className="check-label">
              <input
                type="checkbox"
                checked={showName}
                disabled={busy}
                onChange={(e) => setShowName(e.target.checked)}
              />{' '}
              Afficher mon nom
            </label>
            {showName && (
              <label>
                Nom à afficher
                <input
                  maxLength={60}
                  value={name}
                  disabled={busy}
                  onChange={(e) => setName(e.target.value)}
                />
              </label>
            )}
          </div>
          {medals.total > medals.limit && (
            <details className="recap-share-options">
              <summary>
                Choisir les succès à afficher ({medals.visible.length}/{medals.limit})
              </summary>
              <p className="sub">Décoche un succès pour en sélectionner un autre.</p>
              {data.medals.map((m) => {
                const checked = medals.visible.some((value) => value.id === m.id)
                return (
                  <label key={m.id} className="check-label">
                    <input
                      type="checkbox"
                      checked={checked}
                      disabled={busy || (!checked && medals.visible.length >= medals.limit)}
                      onChange={(e) => toggleMedal(m.id, e.target.checked)}
                    />
                    <Medal icon={m.icon} size={30} />
                    {m.label}
                  </label>
                )
              })}
            </details>
          )}
          <div className={'recap-share-preview ' + format}>
            <Poster
              event={event}
              data={data}
              format={format}
              name={showName ? name.trim() : ''}
              showRank={showRank}
              selectedIds={selections[format]}
              svgRef={ref}
            />
          </div>
          {error && (
            <p role="alert" className="admin-error">
              {error}
            </p>
          )}
          <button type="button" disabled={busy} onClick={() => void download()}>
            {busy ? 'Génération…' : 'Télécharger le PNG'}
          </button>
        </div>
      )}
    </div>
  )
}
