export type OnboardingScreen = 'checking' | 'feedback' | 'event' | 'team' | 'bonus' | null
export function onboardingScreen(options: {
  page: string
  ready: boolean
  recovery: boolean
  feedback: string | null
  callbackPending: boolean
  connected: boolean
  event: boolean
  team: boolean
  bonus: boolean
}): OnboardingScreen
