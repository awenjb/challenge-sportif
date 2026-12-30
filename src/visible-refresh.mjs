// Browser refresh scheduling: no requests while hidden, no overlapping ticks.
export const REFRESH_MS = 5 * 60 * 1000

export function startVisibleRefresh({
  document,
  window,
  refresh,
  interval = REFRESH_MS,
  focusInterval = interval
}) {
  let stopped = false
  let pending = false
  let lastStart = -Infinity

  async function tick(minimumInterval = interval) {
    if (stopped || document.visibilityState !== 'visible' || pending) return
    if (Date.now() - lastStart < minimumInterval) return
    pending = true
    lastStart = Date.now()
    try {
      await refresh()
    } catch {
      // The caller owns error display. Try again on the next timer or focus.
    } finally {
      pending = false
    }
  }

  void tick()
  const timer = window.setInterval(() => tick(), interval)
  const onFocus = () => void tick(focusInterval)
  document.addEventListener('visibilitychange', onFocus)
  window.addEventListener('focus', onFocus)
  return () => {
    stopped = true
    window.clearInterval(timer)
    document.removeEventListener('visibilitychange', onFocus)
    window.removeEventListener('focus', onFocus)
  }
}

// Slower background reads for views where live updates are less useful.
export function screenRefreshInterval(screen, finished = false) {
  if (screen === 'Administration') return 5 * 60 * 1000
  if (finished) return 30 * 60 * 1000
  return screen === 'Classements' ? 60 * 1000 : 2 * 60 * 1000
}
