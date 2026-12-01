// Browser refresh scheduling: no requests while hidden, no overlapping ticks.
export const REFRESH_MS = 5 * 60 * 1000

export function startVisibleRefresh({ document, window, refresh, interval = REFRESH_MS }) {
  let stopped = false
  let pending = false
  let lastSuccess = -Infinity

  async function tick() {
    if (stopped || document.visibilityState !== 'visible' || pending) return
    if (Date.now() - lastSuccess < interval) return
    pending = true
    try {
      await refresh()
      lastSuccess = Date.now()
    } catch {
      // The caller owns error display. Try again on the next timer or focus.
    } finally {
      pending = false
    }
  }

  void tick()
  const timer = window.setInterval(tick, interval)
  document.addEventListener('visibilitychange', tick)
  window.addEventListener('focus', tick)
  return () => {
    stopped = true
    window.clearInterval(timer)
    document.removeEventListener('visibilitychange', tick)
    window.removeEventListener('focus', tick)
  }
}
