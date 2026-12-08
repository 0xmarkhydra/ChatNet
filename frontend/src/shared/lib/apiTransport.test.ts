import { describe, expect, it, vi } from 'vitest'
import { ApiRequestError, classifyApiError, httpApiError, legacyMutationFailure } from './apiErrors'
import { createApiTransport } from './apiTransport'
import { SessionResponseCache } from './sessionCache'
import type { Session } from '../types/session'

const session: Session = {
  token: 'test-token',
  sessionId: 'session-1',
  user: { id: 7, email: 'test@example.com', username: 'test', displayName: 'Test' },
}

function setup(request: (path: string, init?: RequestInit, id?: string) => Promise<Response>) {
  let current: Session | null = session
  const cache = new SessionResponseCache()
  const pendingRequests = new Set<symbol>()
  const mutationRequests = new Map<string, Promise<Response>>()
  const apiFetch = createApiTransport({
    cache, client: { request }, session, getSession: () => current,
    pendingRequests, mutationRequests,
  })
  return { apiFetch, cache, pendingRequests, mutationRequests, changeSession: (value: Session | null) => { current = value } }
}

describe('API error classification', () => {
  it('keeps HTTP failures separate from session expiration', () => {
    expect(httpApiError(new Response(null, { status: 403 }))?.kind).toBe('http')
    expect(httpApiError(new Response(null, { status: 401 }))?.kind).toBe('session-expired')
    expect(httpApiError(new Response(null, { status: 200 }))).toBeNull()
  })
  it('does not claim an ambiguous mutation is safe to retry', async () => {
    expect(classifyApiError(new TypeError('network'), true).kind).toBe('ambiguous-mutation')
    expect(classifyApiError(new Error('Phiên đăng nhập đã thay đổi.'), true).kind).toBe('session-changed')
    const response = legacyMutationFailure(new Error('network'))
    expect(response.status).toBe(503)
    expect(await response.json()).toEqual({ error: 'Chưa xác nhận được kết quả. Kiểm tra dữ liệu trước khi thử lại.' })
  })
})

describe('framework-independent API transport', () => {
  it('deduplicates cacheable GET requests and clones each response', async () => {
    let finish!: (response: Response) => void
    const requester = vi.fn(() => new Promise<Response>((resolve) => { finish = resolve }))
    const { apiFetch } = setup(requester)
    const first = apiFetch('/api/posts')
    const second = apiFetch('/api/posts')
    finish(Response.json({ items: [1] }))
    expect(await (await first).json()).toEqual({ items: [1] })
    expect(await (await second).json()).toEqual({ items: [1] })
    expect(requester).toHaveBeenCalledTimes(1)
  })

  it('keeps distinct idempotency keys separate and coalesces only identical keyed writes', async () => {
    const finish: Array<(response: Response) => void> = []
    const requester = vi.fn(() => new Promise<Response>(resolve => { finish.push(resolve) }))
    const { apiFetch, mutationRequests } = setup(requester)
    const body = JSON.stringify({ content: 'same content' })
    const first = apiFetch('/api/posts', { method: 'POST', body, headers: { 'Idempotency-Key': 'intent_aaaaaaaaaaaaaaaaaaaa' } })
    const replay = apiFetch('/api/posts', { method: 'POST', body, headers: new Headers({ 'idempotency-key': 'intent_aaaaaaaaaaaaaaaaaaaa' }) })
    const second = apiFetch('/api/posts', { method: 'POST', body, headers: { 'Idempotency-Key': 'intent_bbbbbbbbbbbbbbbbbbbb' } })
    expect(requester).toHaveBeenCalledTimes(2)
    finish[0](Response.json({ id: 1 }))
    finish[1](Response.json({ id: 2 }))
    expect(await (await first).json()).toEqual({ id: 1 })
    expect(await (await replay).json()).toEqual({ id: 1 })
    expect(await (await second).json()).toEqual({ id: 2 })
    expect(mutationRequests.size).toBe(0)
  })

  it('does not hide a same-key changed-payload conflict or coalesce with an unkeyed write', async () => {
    const requester = vi.fn(async (_path: string, init?: RequestInit) =>
      Response.json({}, { status: init?.body === 'changed' ? 409 : 201 }))
    const { apiFetch } = setup(requester)
    const headers = { 'Idempotency-Key': 'intent_aaaaaaaaaaaaaaaaaaaa' }
    const responses = await Promise.all([
      apiFetch('/api/posts', { method: 'POST', body: 'original', headers }),
      apiFetch('/api/posts', { method: 'POST', body: 'changed', headers }),
      apiFetch('/api/posts', { method: 'POST', body: 'original' }),
    ])
    expect(requester).toHaveBeenCalledTimes(3)
    expect(responses.map(response => response.status)).toEqual([201, 409, 201])
  })

  it('invalidates cached GET after a successful write', async () => {
    let reads = 0
    const { apiFetch } = setup(async (_path, init) => {
      if ((init?.method || 'GET') === 'GET') return Response.json({ index: ++reads })
      return Response.json({ ok: true })
    })
    expect(await (await apiFetch('/api/posts')).json()).toEqual({ index: 1 })
    expect(await (await apiFetch('/api/posts')).json()).toEqual({ index: 1 })
    await apiFetch('/api/posts', { method: 'POST', body: '{}' })
    expect(await (await apiFetch('/api/posts')).json()).toEqual({ index: 2 })
  })

  it('preserves legacy 503 response for an unconfirmed mutation', async () => {
    const { apiFetch, pendingRequests, mutationRequests } = setup(async () => { throw new TypeError('offline') })
    const response = await apiFetch('/api/posts', { method: 'POST', body: '{}' })
    expect(response.status).toBe(503)
    expect(pendingRequests.size).toBe(0)
    expect(mutationRequests.size).toBe(0)
  })

  it('rejects both coalesced writes and new requests after the account changes', async () => {
    let finish!: (response: Response) => void
    const request = vi.fn(() => new Promise<Response>(resolve => { finish = resolve }))
    const { apiFetch, changeSession } = setup(request)
    const init = { method: 'POST', body: '{}', headers: { 'Idempotency-Key': 'intent_aaaaaaaaaaaaaaaaaaaa' } }
    const first = apiFetch('/api/posts', init)
    const second = apiFetch('/api/posts', init)
    const outcomes = Promise.allSettled([first, second])
    changeSession({ ...session, user: { ...session.user, id: 8 } })
    await expect(apiFetch('/api/posts', init)).rejects.toBeInstanceOf(ApiRequestError)
    finish(Response.json({ id: 42 }))
    expect((await outcomes).map(value => value.status)).toEqual(['rejected', 'rejected'])
    expect(request).toHaveBeenCalledOnce()
  })

  it('rejects stale GET results after switching sessions', async () => {
    let finish!: (response: Response) => void
    const { apiFetch, changeSession } = setup(() => new Promise((resolve) => { finish = resolve }))
    const result = apiFetch('/api/posts')
    changeSession(null)
    finish(Response.json({ stale: true }))
    await expect(result).rejects.toBeInstanceOf(ApiRequestError)
  })
})
