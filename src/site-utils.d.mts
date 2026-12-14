export type Timeline = {
  team_id: string
  starts_on: string
  ends_on: string
  members: { id: string; name: string; points: { date: string; points: number }[] }[]
}
export function youtubeId(input: string): string | null
export function timelineSeries(t: Timeline): {
  dates: string[]
  series: { id: string; name: string; values: number[] }[]
}
