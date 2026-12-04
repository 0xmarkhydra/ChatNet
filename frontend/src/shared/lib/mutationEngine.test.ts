import { expect, it, vi } from 'vitest'
import { createMutationEngine } from './mutationEngine'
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
