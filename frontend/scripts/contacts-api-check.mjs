import assert from 'node:assert/strict'
import { build } from 'esbuild'
import { fileURLToPath } from 'node:url'

// Match the Feed contract check: bundle TS so extensionless imports resolve.
const bundled = await build({
  entryPoints: [fileURLToPath(new URL('../src/features/contacts/api/contacts.ts', import.meta.url))],
  bundle: true, write: false, platform: 'node', format: 'esm',
})
const {
  listFriends, listFriendRequests, listContactMetadata, updateContactMetadata,
  findDirectConversation, updateFriendRelationship, removeAcceptedFriend,
  blockUser, unblockUser, listBlockedUsers, reportUser,
} = await import('data:text/javascript;base64,' + Buffer.from(bundled.outputFiles[0].contents).toString('base64'))

const recorded = []
const friend = { id: 8, username: 'fixture', online: true }
const incoming = { id: 9, username: 'requester', status: 'pending' }
const request = (path, init) => {
  recorded.push({ path, init: init ?? null })
  if (path === '/api/v1/entities/friends' || path === '/api/v1/entities/friends/requests') {
    const list = path.endsWith('/requests') ? 'requests' : 'friends'
    const row = list === 'friends' ? friend : incoming
    return Promise.resolve(Response.json({
      has: { ['friendConnections:' + list]: [row.id] },
      object: { friendConnections: { [row.id]: row } },
    }))
  }
  return Promise.resolve(new Response(null, { status: 204 }))
}
const responses = await Promise.all([
  listFriends(request),
  listFriendRequests(request),
  listContactMetadata(request),
  updateContactMetadata(request, 8, { nickname: 'N', note: 'Memo', favorite: true }),
  findDirectConversation(request, 'nam 1'),
  updateFriendRelationship(request, 8, 'incoming', false),
  updateFriendRelationship(request, 8, 'outgoing', true),
  updateFriendRelationship(request, 8, 'none', false),
  removeAcceptedFriend(request, 8),
  blockUser(request, 8),
  unblockUser(request, 8),
  listBlockedUsers(request),
  reportUser(request, 8, 'spam', 'description'),
])
const summary = recorded.map(({ path, init }) => [path, init?.method ?? 'GET', init?.cache ?? null])
assert.deepEqual(summary, [
  ['/api/v1/entities/friends', 'GET', 'no-store'],
  ['/api/v1/entities/friends/requests', 'GET', 'no-store'],
  ['/api/contacts', 'GET', 'no-store'],
  ['/api/contacts/8', 'PUT', null],
  ['/api/conversations?type=direct&q=nam%201&limit=100', 'GET', 'no-store'],
  ['/api/friends/8/accept', 'POST', null],
  ['/api/friends/8?direction=outgoing', 'DELETE', null],
  ['/api/friends/8', 'POST', null],
  ['/api/friends/8?direction=accepted', 'DELETE', null],
  ['/api/users/8/block', 'POST', null],
  ['/api/users/8/block', 'DELETE', null],
  ['/api/users/blocked', 'GET', null],
  ['/api/users/8/report', 'POST', null],
])
assert.equal(recorded[3].init.headers['Content-Type'], 'application/json')
assert.deepEqual(JSON.parse(recorded[3].init.body), { nickname: 'N', note: 'Memo', favorite: true })
assert.equal(recorded[12].init.headers['Content-Type'], 'application/json')
assert.deepEqual(JSON.parse(recorded[12].init.body), { reason: 'spam', details: 'description' })
assert.deepEqual(await responses[0].json(), [friend])
assert.deepEqual(await responses[1].json(), [incoming])

// Older clients/servers still use the legacy arrays when the entity route is absent.
for (const [load, paths, row] of [
  [listFriends, ['/api/v1/entities/friends', '/api/friends'], friend],
  [listFriendRequests, ['/api/v1/entities/friends/requests', '/api/friends/requests'], incoming],
]) {
  const calls = [], signal = new AbortController().signal
  const response = await load(async (path, init) => {
    calls.push([path, init?.cache, init?.signal])
    return path === paths[0] ? new Response(null, { status: 404 }) : Response.json([row])
  }, signal)
  assert.deepEqual(calls, paths.map(path => [path, 'no-store', signal]))
  assert.deepEqual(await response.json(), [row])
}
const cancelled = new AbortController(), cancelledCalls = []
cancelled.abort()
const cancelledResponse = await listFriends(async path => {
  cancelledCalls.push(path)
  return new Response(null, { status: 404 })
}, cancelled.signal)
assert.equal(cancelledResponse.status, 404)
assert.deepEqual(cancelledCalls, ['/api/v1/entities/friends'])
console.log('PASS: Contacts API current and legacy request, payload and cancellation contract')
