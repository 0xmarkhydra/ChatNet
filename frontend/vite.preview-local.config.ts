import { defineConfig, mergeConfig } from 'vite'
import base from './vite.config'

export default defineConfig(async (env) => {
  const config = typeof base === 'function' ? await base(env) : await base
  return mergeConfig(config, {
    define: {
      // VITE_JAMENDO_CLIENT_ID comes from your own frontend/.env, never from source.
      'import.meta.env.VITE_API_PROXY': JSON.stringify('1'),
      'import.meta.env.VITE_API_URL': JSON.stringify(''),
    },
    server: {
      proxy: {
        '/api': { target: 'https://api-chat.codelocal.cloud', changeOrigin: true, ws: true },
      },
    },
  })
})