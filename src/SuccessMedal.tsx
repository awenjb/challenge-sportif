import type { ReactNode } from 'react'
import { Glyph, SportGlyph } from './ui'
import { decodeMedal, encodeMedal, finishes, generalIcons, sportIcons } from './success-medals.mjs'
import type { MedalFinish } from './success-medals.mjs'
const glyphs = ['trophy', 'star', 'team', 'activity', 'bolt', 'check', 'calendar', 'sun'] as const
const extra: Record<string, ReactNode> = {
  medal: (
    <>
      <circle cx="12" cy="15" r="5" />
      <path d="M8 11 4 3h5l3 7 3-7h5l-4 8" />
      <path d="m12 13 1 2 2 .5-2 1.5.5 2-1.5-1-1.5 1 .5-2-2-1.5 2-.5z" />
    </>
  ),
  flame: (
    <path d="M13 2c2 6-3 7-1 11 2-1 4-3 4-6 4 4 5 7 3 11a8 8 0 0 1-14-1C3 11 9 8 9 4c2 2 3 4 3 6" />
  ),
  target: (
    <>
      <circle cx="12" cy="12" r="9" />
      <circle cx="12" cy="12" r="5" />
      <circle cx="12" cy="12" r="1" />
    </>
  ),
  heart: <path d="M12 21 4 13C-2 6 6 1 12 7c6-6 14-1 8 6z" />,
  crown: (
    <>
      <path d="m3 6 5 5 4-7 4 7 5-5-2 12H5zM5 21h14" />
    </>
  ),
  flag: <path d="M5 22V3m0 1c6-5 9 5 15 0v11c-6 5-9-5-15 0" />,
  shield: (
    <>
      <path d="m12 3 8 3v6c0 5-4 8-8 10-4-2-8-5-8-10V6z" />
      <path d="m8 12 3 3 5-6" />
    </>
  ),
  diamond: <path d="m3 8 4-5h10l4 5-9 13zM3 8h18M7 3l5 18 5-18" />,
  clock: (
    <>
      <circle cx="12" cy="13" r="8" />
      <path d="M9 2h6m-3 3V2m0 7v5l3 2m4-11 2 2" />
    </>
  ),
  mountain: (
    <>
      <path d="m2 21 7-12 4 6 4-10 5 16zM6 14l3 2 2-2m4-5 2 2 2-1" />
    </>
  ),
  compass: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="m16 8-2 6-6 2 2-6z" />
    </>
  ),
  sparkles: (
    <path d="m12 2 2.5 6.5L21 11l-6.5 2.5L12 20l-2.5-6.5L3 11l6.5-2.5zM20 2v5m-2.5-2.5h5M3 17v5m-2.5-2.5h5" />
  ),
  gift: (
    <>
      <rect x="3" y="8" width="18" height="4" rx="1" />
      <path d="M5 12v9h14v-9M12 8v13m0-13C6 8 5 2 8 3c3 0 4 5 4 5s1-5 4-5c3-1 2 5-4 5" />
    </>
  ),
  laurel: (
    <>
      <path d="M9 21C1 16 1 8 6 3m9 18c8-5 8-13 3-18M3 8l4 2M3 13l6 1m-4 4 6-1M21 8l-4 2m4 3-6 1m4 4-6-1" />
      <path d="m12 5 1.5 3 3.5.5-2.5 2.5.5 3.5-3-1.5-3 1.5.5-3.5L7 8.5l3.5-.5z" />
    </>
  ),
  rocket: (
    <>
      <path d="M9 16c-1-5 3-12 12-13 0 9-7 13-12 13zM9 10 4 11 2 16l7-1m5 1-1 5-5 1 1-6M4 19l-2 3m15-14 2 2" />
      <circle cx="15" cy="9" r="2" />
    </>
  ),
  finish: (
    <>
      <path d="M4 22V3h16v12H4M9 3v12m5-12v12M4 7h16M4 11h16" />
      <path
        fill="currentColor"
        stroke="none"
        d="M4 3h5v4H4zm10 0h6v4h-6zM9 7h5v4H9zm-5 4h5v4H4zm10 0h6v4h-6z"
      />
    </>
  ),
  droplet: <path d="M12 2C9 6.5 5 10 5 15a7 7 0 0 0 14 0c0-5-4-8.5-7-13zM8 15a4 4 0 0 0 4 4" />,
  'flame-double': (
    <>
      <path d="M12 2c2 5-2 8 0 10 2-1 3-3 4-5 3 3 5 6 4 9a8 8 0 0 1-16-1c0-4 3-7 5-10 0 3 1 4 2 5" />
      <path d="M12 13c-1 3-4 4-3 6a3 3 0 0 0 6-1c0-2-2-3-3-5z" />
    </>
  ),
  waves: (
    <path d="M2 6c3-4 7-4 10 0s7 4 10 0M2 12c3-4 7-4 10 0s7 4 10 0M2 18c3-4 7-4 10 0s7 4 10 0" />
  ),
  snowflake: (
    <path d="M12 2v20M3.3 7l17.4 10M3.3 17 20.7 7M9 4l3 3 3-3M9 20l3-3 3 3M4 10l4-1-1-4M20 14l-4 1 1 4M4 14l4 1-1 4M20 10l-4-1 1-4" />
  ),
  sunrise: (
    <>
      <path d="M2 19h20M4 22h16M6 16a6 6 0 0 1 12 0M12 2v4M3 8l3 3m15-3-3 3M2 15h2m16 0h2" />
    </>
  ),
  moon: <path d="M20.8 15.5A9 9 0 0 1 8.5 3.2 9.5 9.5 0 1 0 20.8 15.5z" />,
  hourglass: (
    <>
      <path d="M6 3h12M6 21h12M7 3v4c0 2 2 3 5 5-3 2-5 3-5 5v4m10-18v4c0 2-2 3-5 5 3 2 5 3 5 5v4M8 18l4-3 4 3" />
    </>
  ),
  infinity: (
    <path d="M12 12c-3-4-5-6-8-3a4.2 4.2 0 0 0 0 6c3 3 5 1 8-3s5-6 8-3a4.2 4.2 0 0 1 0 6c-3 3-5 1-8-3z" />
  ),
  footprints: (
    <>
      <path d="M7 14c-3 0-4-3-4-5s1-5 3-5 4 3 4 6-1 4-3 4zm10 6c-2 0-4-2-4-5s1-6 4-6 4 3 4 6-2 5-4 5zM5 17l4-1m6 6 4-1" />
    </>
  ),
  'trend-up': (
    <>
      <path d="M3 18l6-6 4 4 8-10M15 6h6v6M3 22h18" />
    </>
  ),
  handshake: (
    <>
      <path d="M2 8l4-4 5 2 2-1 5 1 4 5-5 7-2 1-3-1-2 1-8-8zM6 4l3 4-3 4m12-6-4 5-4-3-2 2 7 7M7 13l5 5" />
    </>
  ),
  battery: (
    <>
      <rect x="2" y="6" width="18" height="12" rx="2" />
      <path d="M22 10v4M11 8l-4 5h4l-1 3 5-5h-4z" />
    </>
  ),
  'sport-pushup': (
    <>
      <circle cx="19" cy="6" r="2" />
      <path d="m17 9-7 3-7 6H1m16-9-1 6-3 5h6M3 18h4" />
    </>
  ),
  'sport-lunge': (
    <>
      <circle cx="12" cy="4" r="2" />
      <path d="m12 6-1 7 5 2-1 5h5m-9-7-5 6H2m10-11 5 3 3-2" />
    </>
  ),
  'sport-burpee': (
    <>
      <circle cx="12" cy="5" r="2" />
      <path d="M12 7v7m0-6L6 3m6 5 6-5m-6 11-5 7m5-7 5 7M2 15V8m-2 2 2-2 2 2m18 5V8m-2 2 2-2 2 2" />
    </>
  ),
  'sport-light': <path d="M3 16h5v5H3zm7-7h5v12h-5zm7-6h5v18h-5z" opacity=".6" />,
  'sport-moderate': (
    <>
      <path d="M3 16h5v5H3zm7-7h5v12h-5z" fill="currentColor" />
      <path d="M17 3h5v18h-5z" opacity=".5" />
    </>
  ),
  'sport-high': <path fill="currentColor" d="M3 16h5v5H3zm7-7h5v12h-5zm7-6h5v18h-5z" />
}
// SVG-only symbol, reusable inside the share poster without HTML or external CSS.
export function MedalSymbol({ icon, size = 24 }: { icon: string; size?: number }) {
  const { key } = decodeMedal(icon)
  const basic = glyphs.find((g) => g === key)
  return basic ? (
    <Glyph name={basic} size={size} />
  ) : extra[key] ? (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      {extra[key]}
    </svg>
  ) : (
    <SportGlyph name={key.slice(6)} size={size} />
  )
}
export function Medal({
  icon,
  earned = true,
  size = 46,
  showTitle = true
}: {
  icon: string
  earned?: boolean
  size?: number
  showTitle?: boolean
}) {
  const { key, finish } = decodeMedal(icon)
  const name =
    (generalIcons as Record<string, string>)[key] ??
    (sportIcons as Record<string, string>)[key] ??
    'Trophée'
  return (
    <span
      className={'success-medal medal-' + (earned ? finish : 'locked')}
      style={{ width: size, height: size }}
      title={showTitle ? name + ' · ' + (earned ? finishes[finish] : 'Non obtenu') : undefined}
      aria-hidden="true"
    >
      {!earned ? (
        <Glyph name="trophy" size={Math.round(size * 0.49)} />
      ) : (
        <MedalSymbol icon={icon} size={Math.round(size * 0.51)} />
      )}
    </span>
  )
}
export function MedalPicker({
  value,
  onChange,
  disabled,
  legend = 'Icône du succès'
}: {
  value: string
  onChange: (v: string) => void
  disabled: boolean
  legend?: string
}) {
  const { key, finish } = decodeMedal(value)
  return (
    <fieldset className="medal-picker" disabled={disabled}>
      <legend>{legend}</legend>
      <div className="medal-picker-preview">
        <Medal icon={value} size={64} />
        <div>
          <strong>Aperçu</strong>
          <small>
            {(generalIcons as Record<string, string>)[key] ??
              (sportIcons as Record<string, string>)[key]}{' '}
            · {finishes[finish]}
          </small>
        </div>
      </div>
      <div className="medal-finish-options" role="group" aria-label="Finition">
        {(Object.entries(finishes) as [MedalFinish, string][]).map(([k, label]) => (
          <button
            type="button"
            className="medal-choice"
            key={k}
            aria-pressed={finish === k}
            onClick={() => onChange(encodeMedal(key, k))}
          >
            <Medal icon={encodeMedal(key, k)} size={38} />
            <small>{label}</small>
          </button>
        ))}
      </div>
      {[
        ['Sports', sportIcons],
        ['Autres symboles', generalIcons]
      ].map(([label, options]) => (
        <div className="medal-picker-group" key={label as string}>
          <strong>{label as string}</strong>
          <div className="medal-icon-options" role="group" aria-label={label as string}>
            {Object.entries(options as Record<string, string>).map(([k, name]) => (
              <button
                type="button"
                className="medal-choice"
                aria-pressed={key === k}
                key={k}
                title={name}
                aria-label={name}
                onClick={() => onChange(encodeMedal(k, finish))}
              >
                <Medal icon={encodeMedal(k, finish)} size={38} />
                <small>{name}</small>
              </button>
            ))}
          </div>
        </div>
      ))}
    </fieldset>
  )
}
