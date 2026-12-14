export function orderSports<T extends { label: string }>(rows: readonly T[]): T[]
export function sportKey(label: string): string
