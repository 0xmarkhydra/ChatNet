import { describe, expect, it, vi } from 'vitest'
import type { ApiRequest } from '../../../shared/types/api'
import { createSessionMutationEngine } from '../../../shared/lib/mutationEngine'
import { submitPost } from './posts'
import { submitComment } from './comments'
import { submitStory } from './stories'

const key = 'intent_aaaaaaaaaaaaaaaaaaaa'
const post = { content: 'test', attachments: [], visibility: 'public' as const, background: '' }
const story = { text: 'test', background: 'berry' as const }
const cases: Array<[string, (request: ApiRequest, key?: string) => Promise<Response>]> = [
  ['/api/posts', (request, intentKey) => submitPost(request, post, intentKey)],
  ['/api/posts/1/comments', (request, intentKey) => submitComment(request, 1, 'test', undefined, undefined, intentKey)],
  ['/api/stories', (request, intentKey) => submitStory(request, story, intentKey)],
]

describe('Feed create API idempotency contract', () => {
  it.each(cases)('preserves the payload and explicitly supplied key for %s', async (path, submit) => {
    const request = vi.fn<ApiRequest>(async () => Response.json({ id: 1 }))
    await submit(request)
    await submit(request, key)
    await submit(request, key)
    const [legacy, first, replay] = request.mock.calls
    expect(legacy[0]).toBe(path)
    expect(first[0]).toBe(path)
    expect(replay[0]).toBe(path)
    expect(new Headers(legacy[1]?.headers).has('Idempotency-Key')).toBe(false)
    expect(new Headers(first[1]?.headers).get('Idempotency-Key')).toBe(key)
    expect(new Headers(replay[1]?.headers).get('Idempotency-Key')).toBe(key)
    expect(first[1]?.method).toBe('POST')
    expect(first[1]?.body).toBe(legacy[1]?.body)
    expect(replay[1]?.body).toBe(first[1]?.body)
    expect(request).toHaveBeenCalledTimes(3)
  })

  it.each(cases)('replays a lost ACK with one key and commits once through the engine for %s', async (path, submit) => {
    const request = vi.fn<ApiRequest>()
      .mockResolvedValueOnce(Response.json({ error: 'unconfirmed' }, { status: 503 }))
      .mockResolvedValueOnce(Response.json({ id: 12 }, { status: 201 }))
    const commit = vi.fn()
    const rollback = vi.fn()
    const engine = createSessionMutationEngine()
    try {
      vi.stubEnv('VITE_FEED_CREATE_IDEMPOTENCY', '1')
      vi.stubEnv('VITE_FEED_CREATE_REPLAY', '1')
      const result = await engine.runFeedCreate('create:' + path, {
        preview: vi.fn(),
        request: async (intentKey, withReplay) => {
          const response = await submit(withReplay(request), intentKey)
          if (!response.ok) throw new Error('Unconfirmed')
          return response.json()
        },
        commit, rollback,
      })
      expect(result).toEqual({ id: 12 })
      expect(commit).toHaveBeenCalledExactlyOnceWith({ id: 12 })
      expect(rollback).not.toHaveBeenCalled()
      expect(request).toHaveBeenCalledTimes(2)
      const [first, replay] = request.mock.calls
      expect(first[0]).toBe(path)
      expect(replay[0]).toBe(path)
      expect(first[1]?.body).toBe(replay[1]?.body)
      const originalKey = new Headers(first[1]?.headers).get('Idempotency-Key')
      expect(originalKey).toMatch(/^[A-Za-z0-9_-]{22,100}$/)
      expect(new Headers(replay[1]?.headers).get('Idempotency-Key')).toBe(originalKey)
    } finally { vi.unstubAllEnvs() }
  })
})
