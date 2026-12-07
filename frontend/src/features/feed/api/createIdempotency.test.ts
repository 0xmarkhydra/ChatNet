import { describe, expect, it, vi } from 'vitest'
import type { ApiRequest } from '../../../shared/types/api'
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
})
