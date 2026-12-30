import type { Activity } from './app-model'
export function applyActivityChange(
  history: Activity[],
  id: string,
  row: Activity | null
): Activity[]
