import test from 'node:test'
import assert from 'node:assert/strict'
import { inspectSource } from './audit-frontend-mutations.mjs'

test('extracts literal writes and their feature / line', () => {
  const calls = inspectSource('features/feed/api/posts.ts', `
export function post(request) {
  return request('/api/posts', { method: 'POST', body: '{}' })
}
`)
  assert.equal(calls.length, 1)
  assert.deepEqual(calls[0], {
    file: 'features/feed/api/posts.ts', line: 3, feature: 'feed',
    method: 'POST', write: true, ambiguous: false, target: "'/api/posts'",
  })
})

test('does not silently treat dynamic methods as reads', () => {
  const [call] = inspectSource('features/chat/api/messages.ts', `
request('/api/messages', { method: condition ? 'PUT' : 'DELETE' })
`)
  assert.equal(call.method, 'DYNAMIC')
  assert.equal(call.ambiguous, true)
  assert.equal(call.write, false)
})

test('distinguishes explicit reads, spread options, and non-API calls', () => {
  const calls = inspectSource('features/contacts/hooks/useContacts.ts', `
request('/api/friends')
apiFetch('/api/friends', { cache: 'no-store' })
fetch('https://example.com')
request('/api/friends', { ...options })
`)
  assert.deepEqual(calls.map(call => call.method), ['GET', 'GET', 'UNKNOWN'])
})

test('ignores business methods not invoking an HTTP transport', () => {
  assert.deepEqual(inspectSource('features/feed/hooks/usePostSync.ts', `
syncPost({ method: 'POST' })
`), [])
})
