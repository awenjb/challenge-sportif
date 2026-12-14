import type { Rank } from './ui'
export function sortRankRows(rows: Rank[], mode: string): Rank[]
export function rankMovement(
  row: Rank,
  mode: string
): { kind: 'stable' | 'up' | 'down'; text: string; label: string } | null
export function rankingWindow<T extends { id: string }>(
  rows: T[],
  display: 'top' | 'near' | 'all',
  ownId?: string
): { entries: { row: T; rank: number }[]; ownRank: number | null; fallback: boolean }

export function rankingGaps(
  sorted: { id: string; points: number; weekly_points: number }[],
  ownId: string | undefined,
  mode: string
): {
  ahead: number | null
  behind: number | null
  leader: number | null
  position: number
  total: number
} | null
