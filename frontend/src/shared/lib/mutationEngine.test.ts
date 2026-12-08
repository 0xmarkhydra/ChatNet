import { expect, it, vi } from 'vitest'
import { createMutationEngine, createSessionMutationEngine } from './mutationEngine'
import { MutationAlreadyPendingError, MutationScopeExpiredError } from './mutationCoordinator'

function store() {
  const records = new Map<string, string>()
  return {
    getItem: (key: string) => records.get(key) ?? null,
    setItem: (key: string, val: string) => { records.set(key, val) },
    removeItem: (key: string) => { records.delete(key) },
  }
}

it('centralizes optimistic preview, duplicate lock and authoritative commit', async () => {
  const engine = createMutationEngine({ accountId: 7, storage: store() })
  const events: string[] = []
  let finish!: (value: number) => void
  const plan = {
    preview: () => { events.push('preview') },
    request: () => new Promise<number>(resolve => { finish = resolve }),
    commit: (value: number) => { events.push('commit:' + value) },
    rollback: () => { events.push('rollback') },
  }
  const pending = engine.runOptimistic('post:1:save', plan)
  expect(events).toEqual(['preview'])
  await expect(engine.runOptimistic('post:1:save', plan)).rejects.toBeInstanceOf(MutationAlreadyPendingError)
  finish(4)
  await expect(pending).resolves.toBe(4)
  expect(events).toEqual(['preview', 'commit:4'])
})

it('authoritative GET reconciliation never sends a second POST toggle', async () => {
  const engine = createMutationEngine({ accountId: 7, storage: store() })
  const read = vi.fn(async (path: string) => {
    expect(path).toBe('/api/posts/51?comments=none')
    return { id: 51, liked: true }
  })
  const commit = vi.fn()
  await engine.reconcile({ method: 'POST', path: '/api/posts/51/like', read, commit })
  expect(read).toHaveBeenCalledOnce()
  expect(commit).toHaveBeenCalledWith({ id: 51, liked: true })
})

it('unknown and create endpoints cannot pretend they have a verified GET reconciliation', async () => {
  const engine = createMutationEngine({ accountId: 7, storage: store() })
  const read = vi.fn()
  for (const path of ['/api/posts', '/api/unknown', '/api/marketplace/orders']) {
    await expect(engine.reconcile({ method: 'POST', path, read, commit: vi.fn() }))
      .rejects.toThrow('No authoritative read contract')
  }
  expect(read).not.toHaveBeenCalled()
})

it('stale account cannot commit a late server GET response', async () => {
  let current = true
  const engine = createMutationEngine({ accountId: 7, storage: store(), isCurrent: () => current })
  let resolve!: (value: { id: number }) => void
  const commit = vi.fn()
  const pending = engine.reconcile({
    method: 'POST', path: '/api/posts/51/save',
    read: () => new Promise<{ id: number }>(done => { resolve = done }),
    commit,
  })
  current = false
  resolve({ id: 51 })
  await expect(pending).rejects.toBeInstanceOf(MutationScopeExpiredError)
  expect(commit).not.toHaveBeenCalled()
})

it('delegates only verified checkout operations to the durable queue', async () => {
  const storage = store()
  const engine = createMutationEngine({ accountId: 7, storage })
  engine.queueCheckout(8, 'checkout_123456789', '7:2')
  expect(engine.listPending()).toHaveLength(1)
  const sent = vi.fn(async () => ({ id: 82 }))
  await expect(engine.submitCheckoutExplicitly('checkout_123456789', sent))
    .resolves.toEqual({ id: 82 })
  expect(sent).toHaveBeenCalledOnce()
  expect(engine.listPending()).toEqual([])
})

it('runs Feed optimistic mutations without creating or accessing a persistent checkout journal', async () => {
  let current = true
  const engine = createSessionMutationEngine(() => current)
  const events: string[] = []
  let ack!: (value: number) => void
  const request = vi.fn(() => new Promise<number>(resolve => { ack = resolve }))
  const operation = engine.runOptimistic('feed:like:session:71', {
    preview: () => { events.push('preview') },
    request,
    commit: value => { events.push('commit:' + value) },
    rollback: () => { events.push('rollback') },
  })
  expect(events).toEqual(['preview'])
  expect(request).toHaveBeenCalledOnce()
  await expect(engine.runOptimistic('feed:like:session:71', {
    preview: vi.fn(), request, commit: vi.fn(), rollback: vi.fn(),
  })).rejects.toBeInstanceOf(MutationAlreadyPendingError)
  ack(71)
  await expect(operation).resolves.toBe(71)
  expect(events).toEqual(['preview', 'commit:71'])
  expect(engine.isPending('feed:like:session:71')).toBe(false)
  current = false
  await expect(engine.runOptimistic('feed:comment:71', {
    preview: vi.fn(), request, commit: vi.fn(), rollback: vi.fn(),
  })).rejects.toBeInstanceOf(MutationScopeExpiredError)
})

it('issues a fresh Feed create key for each independent intent only when explicitly enabled', async () => {
  const engine = createSessionMutationEngine()
  const request = vi.fn(async (_key: string | undefined) => 42)
  const plan = { preview: vi.fn(), request, commit: vi.fn(), rollback: vi.fn() }
  try {
    vi.stubEnv('VITE_FEED_CREATE_IDEMPOTENCY', '0')
    await engine.runFeedCreate('feed:create', plan)
    expect(request.mock.calls[0][0]).toBeUndefined()
    vi.stubEnv('VITE_FEED_CREATE_IDEMPOTENCY', '1')
    await engine.runFeedCreate('feed:create', plan)
    await engine.runFeedCreate('feed:create', plan)
    const first = request.mock.calls[1][0]
    const second = request.mock.calls[2][0]
    expect(first).toMatch(/^[A-Za-z0-9_-]{22,100}$/)
    expect(second).toMatch(/^[A-Za-z0-9_-]{22,100}$/)
    expect(first).not.toBe(second)
    expect(request).toHaveBeenCalledTimes(3)
  } finally { vi.unstubAllEnvs() }
})

it('does not replay a keyed create or commit after a session change', async () => {
  let current = true
  const engine = createSessionMutationEngine(() => current)
  const request = vi.fn(async (_key: string | undefined) => { throw new TypeError('lost ACK') })
  const commit = vi.fn()
  const rollback = vi.fn()
  try {
    vi.stubEnv('VITE_FEED_CREATE_IDEMPOTENCY', '1')
    await expect(engine.runFeedCreate('feed:create', { preview: vi.fn(), request, commit, rollback }))
      .rejects.toThrow('lost ACK')
    expect(request).toHaveBeenCalledOnce()
    expect(commit).not.toHaveBeenCalled()
    expect(rollback).toHaveBeenCalledOnce()
    let finish!: (id: number) => void
    const pending = engine.runFeedCreate('feed:create', {
      preview: vi.fn(), request: () => new Promise<number>(resolve => { finish = resolve }), commit, rollback,
    })
    current = false
    finish(12)
    await expect(pending).rejects.toBeInstanceOf(MutationScopeExpiredError)
    expect(commit).not.toHaveBeenCalled()
    expect(rollback).toHaveBeenCalledOnce()
  } finally { vi.unstubAllEnvs() }
})

it('never retries an ambiguous Feed creation; only verified read-only reconciliation is eligible', async () => {
  const engine = createSessionMutationEngine(() => true)
  const sends = vi.fn(async () => { throw new TypeError('lost ACK') })
  const rollback = vi.fn()
  await expect(engine.runOptimistic('feed:create', {
    preview: vi.fn(), request: sends, commit: vi.fn(), rollback,
  })).rejects.toThrow('lost ACK')
  expect(sends).toHaveBeenCalledOnce()
  expect(rollback).toHaveBeenCalledOnce()
  const read = vi.fn(async () => ({ id: 11, liked: true, likes: 3 }))
  const commit = vi.fn()
  await engine.reconcile({ method: 'POST', path: '/api/posts/11/like', read, commit })
  expect(read).toHaveBeenCalledWith('/api/posts/11?comments=none')
  expect(commit).toHaveBeenCalledExactlyOnceWith({ id: 11, liked: true, likes: 3 })
  await expect(engine.reconcile({
    method: 'POST', path: '/api/posts/11/comments', read, commit,
  })).rejects.toThrow('No authoritative read contract')
  expect(sends).toHaveBeenCalledOnce()
})
