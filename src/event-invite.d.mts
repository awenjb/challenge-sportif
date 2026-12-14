export type EventInvitation = { event: string | null; code: string | null }
export function eventInvitation(url: string): EventInvitation | null
export function eventLink(url: string, event: string | null, code: string | null): string
export function clearEventLink(url: string): string
export function validEventCode(code: string): boolean

export function enrolledEventId(
  invitation: EventInvitation | null,
  editions: readonly { id: string; enrolled?: boolean }[],
  contextOwner: string,
  userId: string | undefined,
  suspended?: boolean
): string | null
