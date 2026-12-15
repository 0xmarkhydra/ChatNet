import assert from 'node:assert/strict'
import {
  loadProfileNote, saveProfileNote, deleteProfileNote, loadVisitorProfile,
  loadVisitorPosts, reactToVisitorPost, loadOwnProfile, updateOwnProfile, updateOwnProfileMedia,
} from '../src/features/profile/api/profile.ts'

const calls = []
const request = (path, init) => {
  calls.push({ path, init })
  return Promise.resolve(new Response(null, { status: 204 }))
}
await Promise.all([
  loadProfileNote(request, 'trung', true),
  loadProfileNote(request, 'user name', false, true),
  saveProfileNote(request, 'hello', 'friends'),
  deleteProfileNote(request, 'ver-1'),
  loadVisitorProfile(request, 'a b'),
  loadVisitorProfile(request, 'a b', true),
  loadVisitorPosts(request, 'a b'),
  loadVisitorPosts(request, 'a b', 42),
  loadVisitorPosts(request, 'a b', undefined, true),
  reactToVisitorPost(request, 42, '👍'),
  reactToVisitorPost(request, 42, '❤️'),
])
assert.deepEqual(calls.map(({ path, init }) => [path, init?.method || 'GET', init?.cache || null]), [
  ['/api/profile/note', 'GET', null],
  ['/api/users/user%20name/note', 'GET', 'reload'],
  ['/api/profile/note', 'POST', null],
  ['/api/profile/note', 'DELETE', null],
  ['/api/users/a%20b/profile', 'GET', null],
  ['/api/users/a%20b/profile', 'GET', 'reload'],
  ['/api/posts?author=a%20b&limit=15&comments=preview', 'GET', null],
  ['/api/posts?author=a%20b&limit=15&before=42&comments=preview', 'GET', null],
  ['/api/posts?author=a%20b&limit=15&comments=preview', 'GET', 'reload'],
  ['/api/posts/42/like', 'POST', null],
  ['/api/posts/42/reactions', 'POST', null],
])
assert.deepEqual(JSON.parse(calls[2].init.body), { content: 'hello', visibility: 'friends' })
assert.deepEqual(JSON.parse(calls[3].init.body), { version: 'ver-1' })
assert.equal(calls[9].init.body, undefined)
assert.equal(calls[10].init.headers['Content-Type'], 'application/json')
assert.deepEqual(JSON.parse(calls[10].init.body), { emoji: '❤️' })
const identity = { displayName: 'Name', username: 'user', bio: 'Bio', city: 'Hanoi', workplace: '', school: '' }
await loadOwnProfile(request)
assert.deepEqual(calls.at(-1), { path: '/api/profile', init: undefined })
await updateOwnProfile(request, identity)
assert.deepEqual(calls.at(-1), {
  path: '/api/profile',
  init: { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(identity) },
})
await updateOwnProfileMedia(request, 'cover', null)
assert.deepEqual(calls.at(-1), {
  path: '/api/profile/media',
  init: { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: '{"kind":"cover","attachment":null}' },
})
console.log('PASS: profile identity, media, note, visitor profile, timeline and reaction request contracts')