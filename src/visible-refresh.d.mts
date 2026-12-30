export const REFRESH_MS: number
export function startVisibleRefresh(options: {
  document: Document
  window: Window
  refresh: () => Promise<unknown>
  interval?: number
  focusInterval?: number
}): () => void

export function screenRefreshInterval(screen: string, finished?: boolean): number
