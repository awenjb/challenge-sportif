import type { EventCard } from './EventPortal'
import type { FeedEntry } from './ActivityFeed'
import type { FeaturedBonus } from './FeaturedEvents'
import { torontoDate } from './seasonal-theme.mjs'

// Contrats du contexte d’édition et des réponses RPC utilisés par le composant principal.
export type Challenge = EventCard & {
  team_scoring?: string
  group_bonus_points?: number
  group_bonus_min_members?: number
  group_bonus_weekly_limit?: number
}
export type Rule = {
  id: string
  label: string
  unit: string
  units_per_point: number
  full_rate_limit: number | null
  excess_rate: number
  second_rate_limit?: number | null
  final_rate?: number
  weekly_points_cap?: number | null
  rounding?: 'none' | 'floor' | 'nearest'
}
export type Activity = {
  id: string
  rule_id: string
  activity_date: string
  quantity: number
  group_member_ids?: string[]
}
export type Member = { team_id: string | null; display_name?: string }
export type Rank = import('./ui').Rank
export type Team = {
  id: string
  name: string
  invite_code: string
  members: number
  emblem?: string
  motto?: string
}
export type DashboardSummary = {
  quota_count: number
  activity_feed?: FeedEntry[]
  bonus_total?: number
  points: number
  rank: number
  participant_count: number
  daily_points: number | null
  rank_change: number | null
  featured_bonuses?: FeaturedBonus[]
  team: {
    team_id: string
    mode: string
    points: number
    weekly_points: number
    rank: number
    team_count: number
    daily_points: number | null
    rank_change: number | null
  } | null
}
export type RankingBundle = { individual: Rank[]; teams: Rank[] }
export type Peer = { id: string; name: string }
export const fmt = (n: number) =>
  new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(n)
export const today = torontoDate
export const dailyPoints = (n: number | null | undefined) =>
  n == null ? null : (Number(n) > 0 ? '+' : '') + fmt(Number(n)) + ' pts aujourd’hui'
export const dailyRank = (n: number | null | undefined) =>
  n == null
    ? null
    : Number(n) === 0
      ? 'Position stable aujourd’hui'
      : (Number(n) > 0 ? '↑ ' : '↓ ') + fmt(Math.abs(Number(n))) + ' place(s) aujourd’hui'
// Barèmes de prévisualisation uniquement : les éditions réelles utilisent les règles de Supabase.
type DemoRuleRow = [
  label: string,
  unit: string,
  unitsPerPoint: number,
  fullRateLimit: number | null
]
const demoRuleRows: DemoRuleRow[] = [
  ['Course', 'km', 1, 75],
  ['Natation', 'm', 250, 15000],
  ['Marche', 'km', 2, 25],
  ['Vélo', 'km', 3, 300],
  ['Randonnée', 'km', 0.5, 50],
  ['Push-ups', 'rép.', 40, 600],
  ['Squats', 'rép.', 80, 1200],
  ['Fentes', 'rép.', 60, 900],
  ['Burpees', 'rép.', 20, 300],
  ['Planche', 'min', 2, 30],
  ['Aviron', 'km', 2, 100],
  ['Escalade', 'min', 8, 300],
  ['Étirements', 'min', 12, 300],
  ['Yoga', 'min', 12, 300],
  ['Entraînement en circuit', 'min', 6, 300],
  ['Musculation', 'min', 8, 300],
  ['Patinage', 'min', 8, 300],
  ['Ski', 'min', 8, 300],
  ['Intensité faible', 'min', 12, 300],
  ['Intensité modérée', 'min', 8, 300],
  ['Intensité élevée', 'min', 6, 300]
]
export const demoRules: Rule[] = demoRuleRows.map(
  ([label, unit, unitsPerPoint, fullRateLimit], index) => ({
    id: String(index),
    label,
    unit,
    units_per_point: unitsPerPoint,
    full_rate_limit: fullRateLimit,
    excess_rate: 0
  })
)
