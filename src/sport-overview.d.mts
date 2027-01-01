export type SportTotals = {
  activities: number
  declarations: number
  shared: number
  active_days: number
  planned: number
  completed: number
  partial: number
  earned: number
  successes: number
}
export type SportMonth = SportTotals & { month: string }
export type SportVolume = {
  kind: 'challenge' | 'program' | 'shared'
  sport: string
  unit: string
  declarations: number
  quantity: number
}
export type SportEvent = {
  id: string
  name: string
  event_type: 'challenge' | 'program'
  starts_on: string
  ends_on: string
  status: string
  archived: boolean
  activities: number
  points: number | null
  successes: number
  planned: number
  completed: number
  partial: number
  earned: number
}
export type SportHonor = {
  challenge_id: string
  event_name: string
  id: string
  activity_date: string
  label: string
  scope: string
  icon: string
}
export type SportOverview = {
  today: string
  months: SportMonth[]
  sports: (SportVolume & { month: string })[]
  events: SportEvent[]
  recent_successes: SportHonor[]
}
export function adherence(s: Pick<SportTotals, 'planned' | 'completed' | 'earned'>): number | null
export function overviewYears(data: SportOverview): string[]
export function overviewPeriod(
  data: SportOverview,
  year?: string
): {
  totals: SportTotals
  volumes: SportVolume[]
  months: (SportMonth & { future: boolean })[]
}
