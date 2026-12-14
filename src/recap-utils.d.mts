export function recapWeeks(
  start: string,
  end: string,
  today: string
): { week: string; number: number }[]
export function recapDays(
  week: string,
  start: string,
  end: string,
  activeDates: string[]
): { date: string; available: boolean; active: boolean }[]
export function recapChange(
  points: number,
  previous: number | null
): { delta: number; percent: number | null } | null
export function recapSplit(sport: number, bonus: number): number
