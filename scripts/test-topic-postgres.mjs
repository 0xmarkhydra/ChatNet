// Run from the repository root with initdb, pg_ctl and go on PATH.
// Always create a disposable database, regardless of the caller's database URL.
import { execFileSync } from 'node:child_process'
import { randomBytes } from 'node:crypto'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:net'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const port = await new Promise((resolve, reject) => {
  const server = createServer()
  server.on('error', reject)
  server.listen(0, '127.0.0.1', () => {
    const { port } = server.address()
    server.close(() => resolve(port))
  })
})

const temp = mkdtempSync(join(tmpdir(), 'sovo-topic-test-'))
const data = join(temp, 'data')
const pass = join(temp, 'password')
const secret = randomBytes(24).toString('hex')
const run = (exe, args, env = process.env) =>
  execFileSync(exe, args, { env, stdio: 'inherit', windowsHide: true })

let started = false
try {
  writeFileSync(pass, secret, { mode: 0o600 })
  run('initdb', ['-D', data, '--encoding=UTF8', '--locale=C', '-U', 'sovo_test',
    '-A', 'scram-sha-256', '--pwfile=' + pass, '--no-sync'])
  run('pg_ctl', ['-D', data, '-l', join(temp, 'log'), '-o', '-h 127.0.0.1 -p ' + port, '-w', 'start'])
  started = true
  run('go', ['-C', 'backend', 'test', '-count=1', '-v', '-run', process.argv[2] ?? 'Topic|RankedFeed|PlaceDiscovery|NearbyPosts|CommunityDiscovery|CommunityBoard', './cmd/feed', './cmd/chat'], {
    ...process.env,
    CHATNET_TEST_DATABASE_URL: 'postgres://sovo_test:' + secret + '@127.0.0.1:' + port + '/postgres?sslmode=disable',
  })
} finally {
  if (started) run('pg_ctl', ['-D', data, '-m', 'fast', '-w', 'stop'])
  rmSync(temp, { recursive: true, force: true })
}
