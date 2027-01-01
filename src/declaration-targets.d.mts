import type { EventCard } from './EventPortal'
export type DeclarationDestination = {
  event_id: string
  event_name: string
  kind: 'challenge' | 'program'
  target_id: string
  title: string
}
export function defaultTargets(options: DeclarationDestination[]): string[]
export function targetKey(option: DeclarationDestination): string
export function toggleTarget(
  options: DeclarationDestination[],
  selected: string[],
  option: DeclarationDestination,
  checked: boolean
): string[]
export function selectedTargets(
  options: DeclarationDestination[],
  selected: string[]
): Pick<DeclarationDestination, 'kind' | 'target_id'>[]
export function otherActiveEvents(
  events: EventCard[],
  origin: string,
  date: string,
  today: string
): boolean
