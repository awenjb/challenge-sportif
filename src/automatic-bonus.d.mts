export type BonusCriterion =
  | 'activity'
  | 'weekly_days'
  | 'streak'
  | 'team_points'
  | 'weekly_diversity'
  | 'daily_diversity'
  | 'event_diversity'
  | 'weekly_points'
  | 'weekly_quotas'
  | 'half_quotas'
  | 'selected_count'
export type AutomaticBonusRule = {
  id: string
  title: string
  rule_id: string | null
  min_quantity: number
  points: number
  starts_on: string
  ends_on: string
  weekdays: number[]
  frequency: 'once' | 'daily'
  enabled: boolean
  featured?: boolean
  show_team_progress?: boolean
  show_profile_progress?: boolean
  criterion?: BonusCriterion
  threshold?: number
  selected_rule_ids?: string[]
  earned_team_rows?: { id: string; activity_date: string; title: string; points: number }[]
  sport: string | null
  unit: string | null
}
export function automaticBonusRows(
  activities: { rule_id: string; activity_date: string; quantity: number }[],
  rules: AutomaticBonusRule[],
  sportRules?: {
    id: string
    units_per_point: number
    full_rate_limit: number | null
    excess_rate: number
    second_rate_limit?: number | null
    final_rate?: number
    weekly_points_cap?: number | null
    rounding?: string
  }[]
): { id: string; activity_date: string; title: string; points: number }[]
