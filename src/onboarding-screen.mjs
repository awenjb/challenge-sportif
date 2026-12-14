// A single foreground screen during authentication and invitation acceptance.
export function onboardingScreen({
  page,
  ready,
  recovery,
  feedback,
  callbackPending,
  connected,
  event,
  team,
  bonus
}) {
  if (recovery || page === 'account' || page === 'privacy' || page === 'help' || !ready) return null
  if (callbackPending) return 'checking'
  if (feedback && feedback !== 'waiting') return 'feedback'
  if (connected && page === 'challenge') {
    if (event) return 'event'
    if (team) return 'team'
    if (bonus) return 'bonus'
  }
  return null
}
