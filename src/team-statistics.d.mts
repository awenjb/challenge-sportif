type Week = { week: string; sport_points: number; bonus_points: number }
type Member = { id: string; name: string; points: number; weekly_points: number }
export function teamWeekRows(
  weeks: Week[],
  currentWeek: string
): {
  week: string
  index: number
  sportPoints: number
  bonusPoints: number
  points: number
  future: boolean
  current: boolean
}[]
export function teamContributions<T extends Member>(
  members: T[],
  period: 'week' | 'edition'
): (T & { score: number; share: number })[]

export function teamFinalSummary(
  weeks: { week: string; sport_points: number; bonus_points: number }[],
  honors: unknown[]
): {
  sportPoints: number
  bonusPoints: number
  bestWeek: { week: string; points: number } | null
  successCount: number
}
