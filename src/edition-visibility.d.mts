type Edition = { name: string; status: string; archived?: boolean }
export function visibleEditions<T extends Edition>(editions: readonly T[], isAdmin: boolean): T[]
export function showEditionStatus(edition: Edition, isAdmin: boolean): boolean
export function editionStatus(edition: Edition): string
export function editionOptionLabel(edition: Edition, isAdmin: boolean): string
