// Run from the repository root with initdb, pg_ctl and go on PATH.
// Always create a disposable database, regardless of the caller's database URL.
// Use "node scripts/test-topic-postgres.mjs . --redis" for all Feed and Chat tests.
import { once } from 'node:events'
import { setTimeout as delay } from 'node:timers/promises'
import { execFileSync, spawn } from 'node:child_process'
import { randomBytes } from 'node:crypto'
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:net'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const freePort = () => new Promise((resolve, reject) => {
  const server = createServer()
  server.on('error', reject)
  server.listen(0, '127.0.0.1', () => {
    const { port } = server.address()
    server.close(() => resolve(port))
  })
})

const port = await freePort()
const temp = mkdtempSync(join(tmpdir(), 'sovo-topic-test-'))
const data = join(temp, 'data')
const pass = join(temp, 'password')
const secret = randomBytes(24).toString('hex')
const run = (exe, args, env = process.env) =>
  execFileSync(exe, args, { env, stdio: 'inherit', windowsHide: true })

let cache
let started = false
try {
  writeFileSync(pass, secret, { mode: 0o600 })
  run('initdb', ['-D', data, '--encoding=UTF8', '--locale=C', '-U', 'sovo_test',
    '-A', 'scram-sha-256', '--pwfile=' + pass, '--no-sync'])
  run('pg_ctl', ['-D', data, '-l', join(temp, 'log'), '-o', '-h 127.0.0.1 -p ' + port, '-w', 'start'])
  started = true
  // Do not inherit a developer's running Redis. Only ever exercise an isolated instance.
  let cacheAddress = ''
  if (process.argv.includes('--redis')) {
    const cachePort = await freePort()
    const log = join(temp, 'redis.log')
    writeFileSync(join(temp, 'redis.conf'), [
      'bind 127.0.0.1', 'port ' + cachePort, 'logfile "redis.log"', 'save ""', 'appendonly no',
    ].join('\n')+'\n')
    cache = spawn(process.platform === 'win32' ? 'memurai.exe' : 'redis-server', ['redis.conf'], {
      cwd: temp, windowsHide: true, stdio: 'inherit',
    })
    await once(cache, 'spawn')
    for (let i = 0; i < 100; i++) {
      const output = existsSync(log) ? readFileSync(log, 'utf8') : ''
      if (cache.exitCode !== null) throw Error('Test cache stopped: ' + output)
      if (/ready to accept connections/i.test(output)) {
        cacheAddress = '127.0.0.1:' + cachePort
        break
      }
      await delay(100)
    }
    if (!cacheAddress) throw Error('Test cache did not become ready')
  }
  // The two packages migrate the same disposable database and create overlapping fixtures.
  run('go', ['-C', 'backend', 'test', '-p=1', '-count=1', '-v', '-run', process.argv.slice(2).find(arg => arg !== '--redis') ?? 'Topic|RankedFeed|PlaceDiscovery|NearbyPosts|CommunityDiscovery|CommunityBoard|TravelCommunity|TravelPassportPrivacy|TravelPrivate|TravelCollections|Repost', './cmd/feed', './cmd/chat'], {
    ...process.env,
    CHATNET_TEST_REDIS_ADDR: cacheAddress,
    CHATNET_TEST_DATABASE_URL: 'postgres://sovo_test:' + secret + '@127.0.0.1:' + port + '/postgres?sslmode=disable',
  })
} finally {
  if (cache?.pid && cache.exitCode === null && cache.signalCode === null) {
    const closed = once(cache, 'close')
    cache.kill()
    await closed
  }
  if (started) run('pg_ctl', ['-D', data, '-m', 'fast', '-w', 'stop'])
  rmSync(temp, { recursive: true, force: true })
}
