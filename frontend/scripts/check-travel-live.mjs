// Disposable local Feed + PostgreSQL + Redis integration, using the actual frontend API adapter.
import assert from 'node:assert/strict'
import { createHmac, randomUUID } from 'node:crypto'
import { spawnSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { readTravelPassport, readTravelCatalog, readTravelTrips, saveTravelTrip, deleteTravelTrip, saveTravelVisibility } from '../src/features/profile/api/travelPassport.ts'

const port = Number(process.argv[2])
if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('Pass the local disposable Feed port')
const origin = 'http://127.0.0.1:' + port
const fixtureKey = 'passport-local-fixture-key' // Only for the isolated test container.
const dbName = 'chatnet-passport-fe-db'
const apiName = 'chatnet-passport-fe-api'
const network = 'chatnet-passport-fe-verify'
function docker(args, input) {
  const result = spawnSync('docker', args, { encoding: 'utf8', input, windowsHide: true })
  if (result.status !== 0) throw new Error('Disposable fixture command failed: ' + result.stderr)
  return result.stdout.trim()
}
// Fail closed: never seed or write against a normal/dev/production database or another agent's environment.
const containers = JSON.parse(docker(['inspect', dbName, apiName]))
for (const container of containers) {
  assert.ok(container.NetworkSettings.Networks[network], 'Wrong fixture network')
  assert.ok(container.State.Running, 'Fixture not running')
}
assert.match(containers[1].Config.Image, /^chatnet-travel-fe-verify:/)
assert.equal(containers[0].Config.Image, 'postgres:16-alpine')
assert.ok(containers[0].Config.Env.includes('POSTGRES_DB=passporttest'))
assert.ok(containers[1].Config.Env.includes('JWT_SECRET=' + fixtureKey))
assert.equal(containers[1].NetworkSettings.Ports['8083/tcp'][0].HostPort, String(port))
assert.equal(containers[1].NetworkSettings.Ports['8083/tcp'][0].HostIp, '127.0.0.1')
function sql(value) {
  return docker(['exec', '-i', dbName, 'psql', '-v', 'ON_ERROR_STOP=1', '-qAt', '-U', 'passporttest', '-d', 'passporttest'], value)
}
const suffix = randomUUID().replaceAll('-', '')
const ownerName = 'passport_owner_' + suffix
const visitorName = 'passport_visitor_' + suffix
const ownerSid = randomUUID(), visitorSid = randomUUID()
const signal = new AbortController().signal
function token(id, username, sid) {
  const now = Math.floor(Date.now() / 1000)
  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url')
  const unsigned = encode({ alg: 'HS256', typ: 'JWT' }) + '.' + encode({ uid: id, username, displayName: username, sub: String(id), sid, iat: now, exp: now + 3600 })
  return unsigned + '.' + createHmac('sha256', fixtureKey).update(unsigned).digest('base64url')
}
function transport(auth) {
  return (path, init) => fetch(origin + path, { ...init, headers: { ...init?.headers, Authorization: 'Bearer ' + auth } })
}
async function waitForFeed() {
  for (let i = 0; i < 60; i++) {
    try { if ((await fetch(origin + '/health', { signal: AbortSignal.timeout(2000) })).ok) return } catch {}
    await new Promise(resolve => setTimeout(resolve, 500))
  }
  throw new Error('Disposable Feed did not start')
}
await waitForFeed()
let ownerId, visitorId
try {
  ownerId = Number(sql(`INSERT INTO users(email,username,password_hash,display_name) VALUES('${ownerName}@example.invalid','${ownerName}','test','Owner') RETURNING id;`))
  visitorId = Number(sql(`INSERT INTO users(email,username,password_hash,display_name) VALUES('${visitorName}@example.invalid','${visitorName}','test','Visitor') RETURNING id;`))
  assert.ok(ownerId > 0 && visitorId > 0)
  sql(`INSERT INTO auth_sessions(token_hash,user_id,session_id,expires_at) VALUES ('${ownerSid}',${ownerId},'${ownerSid}',NOW()+interval '1 hour'),('${visitorSid}',${visitorId},'${visitorSid}',NOW()+interval '1 hour');
    INSERT INTO posts(user_id,content,visibility) VALUES
      (${ownerId},'📍 Hanoi [map:21.0285,105.8542]','public'),
      (${ownerId},'📍 Hanoi duplicate [map:21.0285,105.8542]','public'),
      (${ownerId},'📍 Ho Chi Minh City [map:10.7769,106.7009]','public'),
      (${ownerId},'📍 Tokyo [map:35.6762,139.6503]','public'),
      (${ownerId},'📍 Bangkok [map:13.7563,100.5018]','private'),
      (${ownerId},'📍 Text only','public');`)
  const owner = transport(token(ownerId, ownerName, ownerSid))
  const visitor = transport(token(visitorId, visitorName, visitorSid))
  const boundaries = JSON.parse(readFileSync(new URL('../src/features/profile/assets/travel-boundaries.json', import.meta.url)))
  const catalog = await readTravelCatalog(owner, signal)
  assert.equal(catalog.version, boundaries.catalogVersion)
  assert.deepEqual(catalog.provinces.map(item => item.code).sort(), boundaries.vietnam.map(item => item.code).sort())
  const loadOwner = () => readTravelPassport(owner, ownerName, true, signal)
  const loadVisitor = () => readTravelPassport(visitor, ownerName, false, signal)
  let summary = await loadOwner()
  assert.equal(summary.geographyVersion, boundaries.version)
  assert.equal(summary.geographyStatus, 'ready')
  assert.equal(summary.provincesVisited, 2)
  assert.equal(summary.countriesCount, 2)
  assert.deepEqual(summary.provinces.map(item => item.code).sort(), ['01','79'])
  assert.deepEqual(summary.countries.map(item => item.code).sort(), ['JP','VN'])
  assert.equal(summary.tripsCount, 0)
  console.log('PASS: real catalog, geometry version, distinct public check-ins, private/text-only exclusion')
  const today = new Date().toISOString().slice(0, 10)
  const trip = { id: randomUUID(), title: 'Local integration fixture', destination: 'Hanoi', startDate: today, endDate: today, shared: true, current: true, lookingForCompanion: true }
  await saveTravelTrip(owner, trip, signal)
  await saveTravelTrip(owner, trip, signal)
  assert.equal((await readTravelTrips(owner, ownerName, signal)).trips.length, 1)
  assert.equal((await loadOwner()).currentTrip?.id, trip.id)
  await assert.rejects(saveTravelTrip(owner, { ...trip, id: randomUUID() }, signal), { status: 409 })
  await saveTravelTrip(owner, { ...trip, title: 'Edited fixture' }, signal)
  assert.equal((await readTravelTrips(owner, ownerName, signal)).trips[0].title, 'Edited fixture')
  console.log('PASS: actual PUT/replay/edit/current-trip conflict')
  await saveTravelVisibility(owner, 'counts', signal)
  summary = await loadVisitor()
  assert.equal(summary.provincesVisited, 2)
  assert.equal(summary.provincesTotal, null)
  assert.equal(summary.provinces, null)
  assert.equal(summary.trips, null)
  await assert.rejects(readTravelTrips(visitor, ownerName, signal), { status: 404 })
  await saveTravelVisibility(owner, 'private', signal)
  summary = await loadVisitor()
  assert.equal(summary.provincesVisited, null)
  assert.equal(summary.tripsCount, null)
  await saveTravelVisibility(owner, 'details', signal)
  summary = await loadVisitor()
  assert.equal(summary.provincesTotal, catalog.provincesTotal)
  assert.equal(summary.currentTrip?.id, trip.id)
  assert.equal((await readTravelTrips(visitor, ownerName, signal)).trips.length, 1)
  console.log('PASS: private/counts/details and visitor trip access')
  await deleteTravelTrip(owner, trip.id, signal)
  await deleteTravelTrip(owner, trip.id, signal)
  summary = await loadOwner()
  assert.equal(summary.tripsCount, 0)
  assert.equal(summary.currentTrip, null)
  sql(`UPDATE posts SET visibility='private' WHERE user_id=${ownerId} AND content LIKE '📍 Hanoi%';`)
  assert.equal((await loadOwner()).provincesVisited, 1)
  sql(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(${ownerId},${visitorId});`)
  await assert.rejects(loadVisitor())
  assert.equal((await fetch(origin + '/api/feed/travel/catalog')).status, 401)
  console.log('PASS: delete/reconciliation, check-in visibility, blocking and unauthenticated denial')
} finally {
  if (ownerId > 0 || visitorId > 0) sql(`DELETE FROM users WHERE id IN (${ownerId || 0},${visitorId || 0});`)
}
