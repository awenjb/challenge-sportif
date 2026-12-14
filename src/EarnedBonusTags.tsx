import { Glyph } from './ui'
export type EarnedBonus = { title: string; points: number }
export type ActivityBonusAward = EarnedBonus & { activity_id: string }
export type QRBonusOffer = {
  id: string
  title: string
  description: string
  points: number
  starts_on: string
  ends_on: string
  claimed: boolean
}
const fmt = (n: number) => new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
export function EarnedBonusTags({ bonuses }: { bonuses?: EarnedBonus[] }) {
  if (!bonuses?.length) return null
  return (
    <div className="earned-bonus-tags">
      {bonuses.map((b, i) => (
        <span key={i} className="earned-bonus-tag" title={b.title}>
          <Glyph name="bolt" size={14} />
          <span>
            {b.title} · +{fmt(Number(b.points))} pts
          </span>
        </span>
      ))}
    </div>
  )
}
