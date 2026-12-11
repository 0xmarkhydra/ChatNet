import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

const read = (path: string) => readFileSync(new URL('../../' + path, import.meta.url), 'utf8')
describe('Story music production build configuration', () => {
  it.each(['Dockerfile.frontend', 'Dockerfile'])('passes the public Jamendo ID into the Vite build in %s', path => {
    const dockerfile = read(path)
    const build = dockerfile.split(/\nFROM /)[0]
    expect(build).toMatch(/^ARG VITE_JAMENDO_CLIENT_ID\s*$/m)
    expect(build).toMatch(/^ENV VITE_JAMENDO_CLIENT_ID=\$\{VITE_JAMENDO_CLIENT_ID\}\s*$/m)
    expect(build.indexOf('ENV VITE_JAMENDO_CLIENT_ID=')).toBeLessThan(build.indexOf('RUN npm run build'))
  })
  it('supports optional Compose build-time configuration and documents blank placeholders', () => {
    const compose = read('docker-compose.yml')
    expect(compose).toMatch(/VITE_JAMENDO_CLIENT_ID:\s*\$\{VITE_JAMENDO_CLIENT_ID:-\}/)
    for (const path of ['.env.example', 'frontend/.env.example']) {
      expect(read(path)).toMatch(/^VITE_JAMENDO_CLIENT_ID=\s*$/m)
    }
  })
})
