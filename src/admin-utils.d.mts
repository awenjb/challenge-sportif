export function csvText(rows: (string | number | null)[][]): string

export function administrationAccess<T extends { id: string }>(options: {
  active: boolean
  isAdmin: boolean
  managedIds: readonly string[]
  editions: readonly T[]
}): { siteAdmin: boolean; eventAdmin: boolean; editions: T[] }
export function managedEditionId(editions: readonly { id: string }[], preferredId: string): string
