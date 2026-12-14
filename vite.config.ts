import { defineConfig, loadEnv } from 'vite'
import { version } from './package.json'
export default defineConfig(({ mode, command }) => {
  const env = loadEnv(mode, '.', 'VITE_')
  const configured = env.VITE_SUPABASE_URL
  let api = ''
  if (configured) {
    const u = new URL(configured)
    if (u.protocol !== 'https:' && u.protocol !== 'http:') throw Error('URL Supabase invalide')
    api = u.origin
  }
  // Limiter les origines du site compilé au backend configuré et à la vidéo intégrée.
  const csp = [
    "default-src 'self'",
    "script-src 'self'",
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob:",
    "font-src 'self'",
    "connect-src 'self'" + (api ? ' ' + api : ''),
    'frame-src https://www.youtube-nocookie.com',
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'"
  ].join('; ')
  return {
    base: './',
    define: { __APP_VERSION__: JSON.stringify(version) },
    build: {
      rollupOptions: {
        output: {
          manualChunks(id) {
            if (id.includes('/node_modules/@supabase/')) return 'supabase'
          }
        }
      }
    },
    plugins:
      command === 'build'
        ? [
            {
              name: 'production-csp',
              transformIndexHtml() {
                return [
                  {
                    tag: 'meta',
                    attrs: { 'http-equiv': 'Content-Security-Policy', content: csp },
                    injectTo: 'head-prepend'
                  }
                ]
              }
            }
          ]
        : []
  }
})
