export type StreakBonus = {
  id: string
  title: string
  threshold: number
  points: number
  frequency: 'once' | 'daily'
  starts_on: string
  ends_on: string
  earned_count: number
}
export type ProfileStatistics = {
  starts_on: string
  ends_on: string
  bonus_max?: number
  streak_bonuses?: StreakBonus[]
  days: { activity_date: string; sport_points: number; bonus_points: number; activities: number }[]
  sports: {
    rule_id: string
    label: string
    unit: string
    quantity: number
    points: number
    activities: number
  }[]
}
export function addDays(d: string, n: number): string
export function elapsedDays(start: string, end: string): number
export function summarizeStats(stats: ProfileStatistics): {
  activeDays: number
  elapsed: number
  current: number
  best: number
  weekly: Map<string, number>
  bestWeek: [string, number] | null
  total: number
}
export function progression(stats: ProfileStatistics): { date: string; points: number }[]
export function monthCells(month: string): (string | null)[]
export function shiftMonth(month: string, delta: number): string
export function weekWindow(
  stats: ProfileStatistics,
  offset?: number,
  size?: number
): { date: string; points: number }[]
export function editionWeeks(
  stats: ProfileStatistics,
  plannedEnd?: string
): {
  date: string
  points: number
  sportPoints: number
  bonusPoints: number
  future: boolean
  current: boolean
}[]

export function streakBonusProgress(
  stats: ProfileStatistics,
  bonus: StreakBonus,
  asOf?: string
): { progress: number; earned: number; complete: boolean; upcoming: boolean; ended: boolean }
