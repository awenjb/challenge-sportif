import type { Session } from '@supabase/supabase-js'
export type AuthCallback = {
  kind: 'confirm' | 'recovery' | null
  error: boolean
  token: string | null
  code: boolean
  active: boolean
}
export function authBaseUrl(value: string): string
export function authRedirect(base: string, kind: 'confirm' | 'recovery'): string
export function authCallback(value: string): AuthCallback
export function callbackOutcome(
  callback: AuthCallback,
  session: Session | null
): 'invalid' | 'recovery' | 'confirmed' | 'check' | null
export function clearAuthCallback(value: string): string
