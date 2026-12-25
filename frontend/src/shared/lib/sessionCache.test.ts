import { describe, expect, it, vi } from 'vitest'
import { SessionCacheInvalidatedError, SessionResponseCache, mutationTags } from './sessionCache'

describe('typed cache invalidation', () => {
 it('reloads the chat list after the chat lock changes', async () => {
  const cache = new SessionResponseCache()
  const load = vi.fn(async () => Response.json([]))
  await cache.read('a', '/api/conversations?limit=25', load)
  cache.invalidate(mutationTags('/api/chat-lock/unlock'))
  await cache.read('a', '/api/conversations?limit=25', load)
  expect(load).toHaveBeenCalledTimes(2)
 })

 it('rejects invalidated in-flight reads without changing the displayed message', async () => {
  const cache = new SessionResponseCache()
  let finish!: (response: Response) => void
  const pending = cache.read('user:session', '/api/profile', () => new Promise(resolve => { finish = resolve }))
  cache.invalidate(['profiles'])
  finish(Response.json({ private: true }))
  await expect(pending).rejects.toMatchObject({
   name: 'SessionCacheInvalidatedError',
   message: 'Dữ liệu đã thay đổi. Hãy thử lại.',
  })
 })

 it('invalidates pending reads when the session changes', async () => {
  const cache = new SessionResponseCache()
  let finish!: (response: Response) => void
  const pending = cache.read('first', '/api/posts', () => new Promise(resolve => { finish = resolve }))
  cache.setScope('second')
  finish(Response.json({ private: true }))
  await expect(pending).rejects.toBeInstanceOf(SessionCacheInvalidatedError)
 })
})

describe('bounded session response cache', () => {
 it('releases expired entries when another cacheable read occurs', async () => {
  const cache = new SessionResponseCache()
  const now = vi.spyOn(Date, 'now').mockReturnValue(1000)
  try {
   await cache.read('a', '/api/posts', async () => Response.json([]))
   await cache.read('a', '/api/profile', async () => Response.json({}))
   now.mockReturnValue(16001)
   await cache.read('a', '/api/stories', async () => Response.json([]))
   // Inspect retained entries, not merely whether an expired hit is refreshed.
   const entries = Reflect.get(cache, 'entries') as Map<string, unknown>
   expect([...entries.keys()]).toEqual(['/api/profile', '/api/stories'])
  } finally { now.mockRestore() }
 })

 it('bounds retained JSON size, prefers recently used entries, and leaves pending reads intact', async () => {
  const cache = new SessionResponseCache()
  const now = vi.spyOn(Date, 'now').mockReturnValue(1000)
  const load = vi.fn(async () => Response.json({ text: 'x'.repeat(900_000) }))
  let finish!: (response: Response) => void
  try {
   const pending = cache.read('a', '/api/conversations/42/messages', () => new Promise(resolve => { finish = resolve }))
   for (let i = 1; i <= 8; i++) await cache.read('a', '/api/posts/' + i, load)
   await cache.read('a', '/api/posts/1', load)
   expect(load).toHaveBeenCalledTimes(8)
   await cache.read('a', '/api/posts/9', load)
   const entries = Reflect.get(cache, 'entries') as Map<string, unknown>
   expect(entries.has('/api/posts/1')).toBe(true)
   expect(entries.has('/api/posts/2')).toBe(false)
   expect(entries.has('/api/conversations/42/messages')).toBe(true)
   expect(entries.size).toBe(9)
   finish(Response.json([]))
   await expect(pending.then(result => result.json())).resolves.toEqual([])
   expect(entries.has('/api/conversations/42/messages')).toBe(false)
   await cache.read('a', '/api/posts/2', load)
   expect(load).toHaveBeenCalledTimes(10)
  } finally { now.mockRestore(); cache.clear() }
 })
})
