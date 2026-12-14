export function groupBonus(
  rows: { activity_date: string; group_member_ids?: string[] }[],
  points: number,
  minMembers: number,
  weeklyLimit?: number
): number
export function intensityDescription(label: string): string

export function groupBonusRows(
  rows: { activity_date: string; group_member_ids?: string[] }[],
  points: number,
  minMembers: number,
  weeklyLimit?: number
): { id: string; activity_date: string; title: string; points: number }[]
