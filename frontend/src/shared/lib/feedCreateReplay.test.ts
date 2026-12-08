import { describe, expect, it, vi } from 'vitest'
import type { ApiRequest } from '../types/api'
import { MutationScopeExpiredError } from './mutationCoordinator'
import { createFeedCreateRequest } from './feedCreateReplay'

const key = 'intent_123456789abcdef'
const body = '{"content":"draft","attachments":[]}'
const init = () => ({ method: 'POST', body, headers: { 'Content-Type': 'application/json', 'Idempotency-Key': key } })
const ambiguous = () => Response.json({ error: 'unconfirmed' }, { status: 503 })

describe('Feed create same-key replay', () => {
  it.each(['/api/posts', '/api/posts/42/comments', '/api/stories'])('replays only the original serialized request for %s', async path => {
    const requests: Array<{ body: string | null | undefined; key: string | null }> = []
    const committed = new Map<string, number>()
    const request = vi.fn<ApiRequest>(async (_path, options) => {
      const headers = new Headers(options?.headers)
      const sentKey = headers.get('Idempotency-Key')
      requests.push({ body: options?.body as string, key: sentKey })
      if (!sentKey) throw new Error('key missing')
      if (!committed.has(sentKey)) {
        committed.set(sentKey, 42)
        return ambiguous()
      }
      return Response.json({ id: committed.get(sentKey) }, { status: 201 })
    })
    const result = await createFeedCreateRequest(request, key, true, () => true)(path, init())
    expect(await result.json()).toEqual({ id: 42 })
    expect(requests).toEqual([{ body, key }, { body, key }])
    expect(committed.size).toBe(1)
  })

  it.each([400, 401, 403, 404, 409, 410, 422, 429, 500])('does not retry HTTP %i', async status => {
    const request = vi.fn<ApiRequest>(async () => Response.json({}, { status }))
    const result = await createFeedCreateRequest(request, key, true, () => true)('/api/posts', init())
    expect(result.status).toBe(status)
    expect(request).toHaveBeenCalledOnce()
  })

  it('does not replay when disabled, missing a key, on non-create endpoints or with a mismatched header', async () => {
    const request = vi.fn<ApiRequest>(async () => ambiguous())
    const scenarios: Array<[boolean, string | undefined, string, RequestInit]> = [
      [false, key, '/api/posts', init()],
      [true, undefined, '/api/posts', init()],
      [true, 'short_key', '/api/posts', { ...init(), headers: { 'Idempotency-Key': 'short_key' } }],
      [true, key, '/api/posts/42/like', init()],
      [true, key, '/api/posts', { ...init(), headers: { 'Idempotency-Key': 'different_key' } }],
      [true, key, '/api/posts', { ...init(), method: 'PATCH' }],
      [true, key, '/api/stories', { ...init(), signal: new AbortController().signal }],
    ]
    for (const [enabled, intentKey, path, options] of scenarios) {
      request.mockClear()
      expect((await createFeedCreateRequest(request, intentKey, enabled, () => true)(path, options)).status).toBe(503)
      expect(request).toHaveBeenCalledOnce()
    }
  })

  it('stops after a single replay and preserves the original ambiguity on a later rejection', async () => {
    for (const secondStatus of [400, 409, 429, 503]) {
      const request = vi.fn<ApiRequest>()
        .mockResolvedValueOnce(ambiguous())
        .mockResolvedValueOnce(Response.json({}, { status: secondStatus }))
      const result = await createFeedCreateRequest(request, key, true, () => true)('/api/stories', init())
      expect(result.status).toBe(503)
      expect(await result.json()).toEqual({ error: 'unconfirmed' })
      expect(request).toHaveBeenCalledTimes(2)
    }
  })

  it('does not replay after the account visit changes', async () => {
    let current = true
    const request = vi.fn<ApiRequest>(async () => { current = false; return ambiguous() })
    await expect(createFeedCreateRequest(request, key, true, () => current)('/api/posts', init()))
      .rejects.toBeInstanceOf(MutationScopeExpiredError)
    expect(request).toHaveBeenCalledOnce()
    await expect(createFeedCreateRequest(request, key, true, () => current)('/api/posts', init()))
      .rejects.toBeInstanceOf(MutationScopeExpiredError)
    expect(request).toHaveBeenCalledOnce()
  })

  it('honors Retry-After instead of immediately replaying', async () => {
    const request = vi.fn<ApiRequest>(async () => new Response(null, { status: 503, headers: { 'Retry-After': '30' } }))
    const result = await createFeedCreateRequest(request, key, true, () => true)('/api/posts', init())
    expect(result.status).toBe(503)
    expect(request).toHaveBeenCalledOnce()
  })

  it('uses a fresh copy of the captured headers and body even if the first transport mutates them', async () => {
    const options = init()
    const request = vi.fn<ApiRequest>()
      .mockImplementationOnce(async (_path, sent) => {
        ;(sent?.headers as Headers).set('Idempotency-Key', 'corrupted')
        if (sent) sent.body = 'changed'
        options.body = 'changed outside'
        return ambiguous()
      })
      .mockImplementationOnce(async (_path, sent) => {
        expect(new Headers(sent?.headers).get('Idempotency-Key')).toBe(key)
        expect(sent?.body).toBe(body)
        return Response.json({ id: 42 }, { status: 201 })
      })
    const result = await createFeedCreateRequest(request, key, true, () => true)('/api/posts', options)
    expect(result.status).toBe(201)
    expect(request).toHaveBeenCalledTimes(2)
  })
})
