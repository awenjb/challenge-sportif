type Event = { id: string; status: string; archived?: boolean; starts_on: string; ends_on: string }
export function formatEventDates(start: string, end: string): string
export function eventProgress(
  e: Event,
  today: string
): { day: number; total: number; finished: boolean } | null
export function eventFilter(e: Event, today: string, f: string): boolean
export function sortPortalEvents<T extends Event>(events: T[], today: string): T[]

export function canPreviewClosedEvent(e: {
  access_mode?: string
  outsider_preview?: boolean
}): boolean
export function portalStatsIds(events: { id: string; status: string }[]): string

export function formatDateRange(start: string, end: string, separator?: string): string

export type EventKind = 'challenge' | 'program'
export type EventKindFilter = 'all' | EventKind
type KindEvent = { event_type?: EventKind }
type EventKindInfo = {
  type: EventKind
  label: string
  singular: string
  icon: 'trophy' | 'calendar'
}
export const eventKinds: EventKindInfo[]
export function eventKind(e: KindEvent): EventKind
export function groupEventKinds<T extends KindEvent>(
  events: T[],
  filter?: EventKindFilter
): (EventKindInfo & { events: T[] })[]
