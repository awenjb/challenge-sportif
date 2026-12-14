import { useMemo, useState } from 'react'
import { timelineSeries } from './site-utils.mjs'
import type { Timeline } from './site-utils.mjs'
const colors = [
  '#128e80',
  '#df7840',
  '#5084ce',
  '#a66ac7',
  '#c29b2e',
  '#d85375',
  '#56965a',
  '#8296aa',
  '#936b4c',
  '#177bba'
]
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
export default function TeamChart({ timeline }: { timeline: Timeline }) {
  const { dates, series } = useMemo(() => timelineSeries(timeline), [timeline])
  const [hidden, setHidden] = useState<string[]>([])
  const [index, setIndex] = useState(-1)
  const visible = series.filter((s) => !hidden.includes(s.id))
  const active = index < 0 ? dates.length - 1 : Math.min(index, dates.length - 1)
  const max = Math.max(1, ...visible.map((s) => s.values.reduce((a, b) => Math.max(a, b), 0)))
  const upper = Math.ceil(max / 4) * 4
  const x = (i: number) => 48 + (dates.length <= 1 ? 0 : i / (dates.length - 1)) * 690
  const y = (p: number) => 218 - (p / upper) * 192
  const ticks = [
    ...new Set([
      0,
      Math.floor((dates.length - 1) / 4),
      Math.floor((dates.length - 1) / 2),
      Math.floor(((dates.length - 1) * 3) / 4),
      dates.length - 1
    ])
  ].filter((i) => i >= 0)
  const color = (id: string) => colors[series.findIndex((s) => s.id === id) % colors.length]
  if (!dates.length) return <p>Le challenge n’a pas encore commencé.</p>
  return (
    <div>
      <p className="sub">
        Points cumulés à la fin de chaque journée, depuis le début de l’édition.
      </p>
      <div className="chart-legend">
        {series.map((s) => (
          <button
            type="button"
            key={s.id}
            aria-pressed={!hidden.includes(s.id)}
            className={'outline ' + (hidden.includes(s.id) ? 'legend-hidden' : '')}
            onClick={() =>
              setHidden((old) =>
                old.includes(s.id) ? old.filter((v) => v !== s.id) : [...old, s.id]
              )
            }
          >
            <span className="chart-dot" style={{ background: color(s.id) }} />
            {s.name}
          </button>
        ))}
      </div>
      <svg
        className="team-chart-svg"
        viewBox="0 0 760 250"
        role="img"
        aria-label="Graphique des points cumulés des membres"
      >
        <title>Progression des points au fil des jours</title>
        {[0, 1, 2, 3, 4].map((i) => (
          <g key={i}>
            <line
              x1="48"
              y1={y((upper * i) / 4)}
              x2="738"
              y2={y((upper * i) / 4)}
              stroke="currentColor"
              opacity=".16"
            />
            <text x="40" y={y((upper * i) / 4) + 4} textAnchor="end">
              {fmt((upper * i) / 4)}
            </text>
          </g>
        ))}
        {ticks.map((i) => (
          <text
            key={i}
            x={x(i)}
            y="239"
            textAnchor={i === 0 ? 'start' : i === dates.length - 1 ? 'end' : 'middle'}
          >
            {dates[i].slice(8, 10)}/{dates[i].slice(5, 7)}
          </text>
        ))}
        {visible.map((s) => (
          <g key={s.id}>
            <polyline
              points={s.values.map((p, i) => x(i) + ',' + y(p)).join(' ')}
              stroke={color(s.id)}
              strokeWidth="2.6"
              fill="none"
              strokeLinejoin="round"
              strokeLinecap="round"
            />
            <circle cx={x(active)} cy={y(s.values[active])} r="4" fill={color(s.id)} />
          </g>
        ))}
        <line
          x1={x(active)}
          x2={x(active)}
          y1="24"
          y2="218"
          stroke="currentColor"
          strokeDasharray="4 4"
          opacity=".45"
        />
      </svg>
      <label>
        Jour affiché : {dates[active]}
        <input
          type="range"
          min={0}
          max={dates.length - 1}
          value={active}
          disabled={dates.length === 1}
          onChange={(e) => setIndex(Number(e.target.value))}
        />
      </label>
      <div className="chart-values">
        {visible.map((s) => (
          <div key={s.id}>
            <span className="chart-dot" style={{ background: color(s.id) }} />
            <span>{s.name}</span>
            <strong>{fmt(s.values[active])} pts</strong>
          </div>
        ))}
      </div>
    </div>
  )
}
