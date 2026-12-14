export function torontoDate(now?: Date): string
export function festiveTheme(date: string): 'halloween' | 'christmas' | undefined
export function effectiveEventTheme(saved: string | null | undefined, date: string): string
export function watchTorontoDate(options: {
  window: Window
  document: Document
  onDate: (date: string) => void
  now?: () => Date
}): () => void
