import { createRequire, Module } from 'node:module'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import ts from 'typescript'

if (!global.gc) throw new Error('Run with node --expose-gc')

const require = createRequire(import.meta.url)
function loadTypeScript(relative, dependencies = {}) {
  const filename = fileURLToPath(new URL(relative, import.meta.url))
  const source = readFileSync(filename, 'utf8')
  const output = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText
  const module = new Module(filename)
  module.filename = filename
  module.require = name => dependencies[name] ?? require(name)
  module._compile(output, filename)
  return module.exports
}

const storeModule = loadTypeScript('../src/shared/api/entityStore.ts')
const { LiveContacts } = loadTypeScript('../src/features/contacts/api/liveContacts.ts', {
  '../../../shared/api/entityStore': storeModule,
})
const { listFriends, listContactMetadata } = loadTypeScript('../src/features/contacts/api/contacts.ts', {
  '../../../shared/api/entityStore': storeModule,
})
const { toContactMetadataIndex } = loadTypeScript('../src/features/contacts/utils/contactMetadata.ts')
const { EntityStore } = storeModule
const count = 100
const copies = 100
const ids = Array.from({ length: count }, (_, index) => index + 1)
const users = Object.fromEntries(ids.map(id => [id, {
  id, version: 1, username: 'user' + id, displayName: 'User ' + id,
  bio: '', city: '', workplace: '', school: '', avatarSet: false, coverSet: false,
}]))
const contacts = Object.fromEntries(ids.map(id => [id, {
  id, version: 1, nickname: '', note: '', favorite: false,
}]))
const snapshot = JSON.stringify({
  schema: 'chatnet.entities.v1', object: { user: users, contact: contacts },
  has: { 'contact:all': ids }, meta: { revisions: { 'contact:all': 1 }, hasMore: false },
})
const delta = JSON.stringify({
  schema: 'chatnet.entities.v1', object: {}, changes: { 'contact:all': { append: [] } },
  meta: { revisions: { 'contact:all': 1 }, hasMore: false },
})
const legacy = JSON.stringify(ids.map(id => ({
  ...users[id], online: false, offlineSince: null,
})))
const legacyMetadata = JSON.stringify(ids.map(id => contacts[id]))

function heap() {
  global.gc()
  return process.memoryUsage().heapUsed
}
let retained = []
let before = heap()
let legacyRequests = 0
for (let i = 0; i < copies; i++) {
  const request = async path => {
    legacyRequests++
    return new Response(path === '/api/contacts' ? legacyMetadata : legacy)
  }
  const friends = await (await listFriends(request)).json()
  const metadata = toContactMetadataIndex(await (await listContactMetadata(request)).json())
  retained.push({ friends, metadata })
}
const legacyHeap = Math.round((heap() - before) / copies)
retained = []
before = heap()
let requests = 0
let snapshotRequests = 0
let refreshRequests = 0
for (let i = 0; i < copies; i++) {
  const live = new LiveContacts(new EntityStore())
  const request = async () => {
    requests++
    return new Response(snapshot)
  }
  const signal = new AbortController().signal
  await live.sync(request, signal)
  snapshotRequests += requests
  requests = 0
  await live.sync(async () => {
    requests++
    return new Response(delta)
  }, signal)
  refreshRequests += requests
  requests = 0
  retained.push({ live, projection: live.project() })
}
const liveHeap = Math.round((heap() - before) / copies)
const live = new LiveContacts(new EntityStore())
const signal = new AbortController().signal
let recoveryRequests = 0
await live.sync(async () => new Response(snapshot), signal)
const change = revision => ({
  type: 'contacts.changed', revision,
  entities: {
    schema: 'chatnet.entities.v1', object: {}, changes: { 'contact:all': { append: [] } },
    meta: { revisions: { 'contact:all': revision } },
  },
})
const applied = live.receive(change(2))
const gapApplied = live.receive(change(4))
if (!applied || gapApplied) throw new Error('Unexpected revision handling')
await live.sync(async () => {
  recoveryRequests++
  return new Response(JSON.stringify(change(4).entities))
}, signal)
if (live.project().friends.length !== count) throw new Error('Recovery lost contacts')
console.log(JSON.stringify({
  contacts: count, copies,
  approximateHeapBytesPerCopy: { legacy: legacyHeap, liveWithProjection: liveHeap },
  contactRequestsPerCopy: {
    legacyInitial: legacyRequests / copies, liveInitial: snapshotRequests / copies,
    liveRefresh: refreshRequests / copies, gapRecovery: recoveryRequests,
  },
  realtimeChangeAppliedWithoutRequest: applied,
}, null, 2))
