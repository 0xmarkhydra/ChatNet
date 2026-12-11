// Cross-platform development preview. Production is a remote API, never a local demo DB.
import { fileURLToPath } from 'node:url'
import { createServer } from 'vite'

const root = fileURLToPath(new URL('../', import.meta.url))
const port = Number(process.argv[2] ?? '5197')
if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('Invalid dev port')
process.chdir(root)
process.env.CHATNET_API_PROXY_TARGET = 'https://api-chat.codelocal.cloud'
process.env.VITE_API_PROXY = '1'
process.env.VITE_API_URL = ''
const server = await createServer({
  root,
  resolve: { preserveSymlinks: true },
  server: { host: '127.0.0.1', port, strictPort: true },
})
await server.listen()
server.printUrls()
console.log('API proxy target:', process.env.CHATNET_API_PROXY_TARGET)