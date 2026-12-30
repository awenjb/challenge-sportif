export function weeklyPoints(
  quantity: number,
  unitsPerPoint: number,
  fullRateLimit: number | null,
  excessRate?: number
): number
export function weekStart(date: string): string

export function rulePoints(
  q: number,
  r: {
    units_per_point: number
    full_rate_limit: number | null
    excess_rate: number
    second_rate_limit?: number | null
    final_rate?: number
    weekly_points_cap?: number | null
    rounding?: 'none' | 'floor' | 'nearest'
  }
): number

export function quotaState(
  quantity: number,
  points: number,
  rule: Parameters<typeof rulePoints>[1],
  fraction?: number
): { volume: boolean; pointCap: boolean; reached: boolean }

export type ScoreRule = Parameters<typeof rulePoints>[1] & { id: string }
export type ScoreActivity = { id: string; rule_id: string; activity_date: string; quantity: number }
export function scoreBreakdown(
  activities: ScoreActivity[],
  rules: ScoreRule[]
): { rule_id: string; week: string; quantity: number; points: number }[]
export function activityImpact(
  activities: ScoreActivity[],
  rules: ScoreRule[],
  replacement: ScoreActivity
): { before: number; after: number; delta: number }
