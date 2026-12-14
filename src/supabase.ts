import { createClient } from '@supabase/supabase-js'
import { authBaseUrl, authCallback } from './auth-flow.mjs'
export const initialAuthCallback = authCallback(window.location.href)
// Les variables VITE_ sont publiques dans le bundle : utiliser uniquement la clé anon/publishable.
const url = import.meta.env.VITE_SUPABASE_URL
const key = import.meta.env.VITE_SUPABASE_ANON_KEY
export const db = url && key ? createClient(url, key) : null
export const redirectTo = authBaseUrl(window.location.href)
