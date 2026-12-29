import { defineConfig, loadEnv } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { fileURLToPath } from 'node:url'
import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'
import { chatCopyImageDevProxy } from './dev/chatCopyImageProxy'
import { chatMediaUploadDevProxy } from './dev/chatMediaUploadProxy'

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, fileURLToPath(new URL('.', import.meta.url)), ['VITE_GIPHY_API_KEY', 'API_KEY_GIPHY'])
  return {
  define: { 'import.meta.env.VITE_GIPHY_API_KEY': JSON.stringify(process.env.VITE_GIPHY_API_KEY || process.env.API_KEY_GIPHY || env.VITE_GIPHY_API_KEY || env.API_KEY_GIPHY || '') },
  // Ignore nested frontend/output snapshots when discovering app dependencies.
  resolve: { dedupe: ['react', 'react-dom'], alias: { '@': fileURLToPath(new URL('./src', import.meta.url)) } },
  optimizeDeps: { entries: ['index.html'] },
  build: { rollupOptions: { input: ['index.html', 'cai-app.html'] } },
  plugins: [
    react(),
    tailwindcss(),
    chatCopyImageDevProxy(),
    chatMediaUploadDevProxy(),
    {
      name: 'version-service-worker',
      apply: 'build',
      generateBundle() {
        this.emitFile({
          type: 'asset',
          fileName: 'sw.js',
          source: readFileSync(new URL('./public/sw.js', import.meta.url), 'utf8')
            .replaceAll('__BUILD_ID__', randomUUID()),
        })
      },
    },
  ],
  server: {
    host: '127.0.0.1',
    port: 5173,
    strictPort: true,
    proxy: process.env.CHATNET_API_PROXY_TARGET ? {
      '/api': { target: process.env.CHATNET_API_PROXY_TARGET, changeOrigin: true, secure: true, ws: true },
    } : process.env.VITE_API_URL?.startsWith('https://') ? {
      '/api': { target: process.env.VITE_API_URL, changeOrigin: true, ws: true },
    } : undefined,
  },
  }
})
