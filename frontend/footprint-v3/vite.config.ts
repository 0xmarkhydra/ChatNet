import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import tailwind from '@tailwindcss/vite'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
const root = fileURLToPath(new URL('..', import.meta.url))
const raw = execFileSync('git', ['show', 'feat/profile-travel-classic-layout:frontend/src/features/profile/assets/travel-boundaries.json'], {cwd:root, encoding:'utf8', maxBuffer:30*1024*1024})
export default defineConfig({root, resolve:{alias:{'@':fileURLToPath(new URL('../src',import.meta.url))}}, plugins:[react(),tailwind(),{name:'preview-geography',resolveId(id){if(id==='virtual:footprint-data')return '\0'+id},load(id){if(id==='\0virtual:footprint-data')return 'export default '+raw}}],server:{host:'127.0.0.1',port:5297,strictPort:true}})
