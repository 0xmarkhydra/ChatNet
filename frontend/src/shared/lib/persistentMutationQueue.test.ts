import { describe, expect, it, vi } from 'vitest'
import {
  createPersistentMutationQueue, DurableMutationError, MutationInFlightError,
  MutationNotOnlineError, MutationSessionChangedError,
} from './persistentMutationQueue'

function store() {
  const entries = new Map<string, string>()
  return {
    getItem: (key: string) => entries.get(key) ?? null,
    setItem: (key: string, value: string) => { entries.set(key, value) },
    removeItem: (key: string) => { entries.delete(key) },
    entries,
  }
}
const key = 'checkout_12345678'
const fingerprint = '1:2|5:1'
const receipt = { id: 91 }

describe('persistent mutation engine', () => {
  it('queues durable, minimal, account-scoped metadata without network calls', () => {
    const storage = store()
    const first = createPersistentMutationQueue({ accountId: 12, storage, now: () => 100 })
    const operation = first.enqueueCheckout(9, key, fingerprint)
    expect(operation).toMatchObject({ accountId: 12, sellerId: 9, state: 'queued', attempts: 0 })
    expect(storage.entries.size).toBe(1)
    const raw = JSON.stringify([...storage.entries])
    expect(raw).not.toContain('Bearer')
    expect(raw).not.toContain('password')
    expect(first.enqueueCheckout(9, key, fingerprint)).toEqual(operation)
    expect(createPersistentMutationQueue({ accountId: 12, storage }).list()).toEqual([operation])
    expect(createPersistentMutationQueue({ accountId: 13, storage }).list()).toEqual([])
  })

  it('never triggers replay merely from restoring persisted queue', async () => {
    const storage = store()
    createPersistentMutationQueue({ accountId: 12, storage }).enqueueCheckout(9, key, fingerprint)
    const fresh = createPersistentMutationQueue({ accountId: 12, storage })
    const request = vi.fn(async () => receipt)
    expect(fresh.list()).toHaveLength(1)
    expect(request).not.toHaveBeenCalled()
    expect(fresh.list()[0].state).toBe('queued')
  })

  it('writes unconfirmed before dispatch and resumes ONLY on explicit same-key retry after lost ACK', async () => {
    const storage = store()
    const queue = createPersistentMutationQueue({ accountId: 12, storage, now: () => 123 })
    queue.enqueueCheckout(9, key, fingerprint)
    const send = vi.fn(async () => { throw new TypeError('lost ACK') })
    await expect(queue.submitExplicitly(key, send)).rejects.toThrow('lost ACK')
    const recovered = createPersistentMutationQueue({ accountId: 12, storage })
    expect(recovered.list()).toMatchObject([{ state: 'unconfirmed', attempts: 1, id: key }])
    const retry = vi.fn(async (item) => {
      expect(item.idempotencyKey).toBe(key)
      expect(item.sellerId).toBe(9)
      return receipt
    })
    await expect(recovered.submitExplicitly(key, retry)).resolves.toEqual(receipt)
    expect(retry).toHaveBeenCalledOnce()
    expect(recovered.list()).toEqual([])
  })

  it('fails closed for offline, corrupted journal, full queue, invalid key and reused key with different body', async () => {
    const storage = store()
    const offline = createPersistentMutationQueue({ accountId: 12, storage, isOnline: () => false })
    offline.enqueueCheckout(9, key, fingerprint)
    const send = vi.fn(async () => receipt)
    await expect(offline.submitExplicitly(key, send)).rejects.toBeInstanceOf(MutationNotOnlineError)
    expect(send).not.toHaveBeenCalled()
    expect(offline.list()[0].state).toBe('queued')
    expect(() => offline.enqueueCheckout(10, key, fingerprint)).toThrow(DurableMutationError)
    expect(() => offline.enqueueCheckout(9, key, '1:3')).toThrow(DurableMutationError)
    expect(() => offline.enqueueCheckout(9, 'short', fingerprint)).toThrow(DurableMutationError)
    storage.setItem('chatnet:mutation-queue:v1:12', '{broken')
    expect(() => offline.enqueueCheckout(9, 'newkey123456', fingerprint)).toThrow(DurableMutationError)
    expect(storage.getItem('chatnet:mutation-queue:v1:12')).toBe('{broken')
  })

  it('does not send if persistence fails, and never silently drops a sent but unconfirmed operation', async () => {
    const storage = store()
    const queue = createPersistentMutationQueue({ accountId: 12, storage })
    queue.enqueueCheckout(9, key, fingerprint)
    const setItem = vi.fn(() => { throw new Error('quota') })
    const broken = createPersistentMutationQueue({ accountId: 12, storage: { ...storage, setItem } })
    const send = vi.fn(async () => receipt)
    await expect(broken.submitExplicitly(key, send)).rejects.toBeInstanceOf(DurableMutationError)
    expect(send).not.toHaveBeenCalled()
    expect(queue.list()[0].state).toBe('queued')
  })

  it('blocks duplicate submissions, defers acknowledgment when account has changed, and keeps unconfirmed for recovery', async () => {
    const storage = store()
    let current = true
    const queue = createPersistentMutationQueue({ accountId: 12, storage, isCurrent: () => current })
    queue.enqueueCheckout(9, key, fingerprint)
    let finish!: (value: { id: number }) => void
    const send = vi.fn(() => new Promise<{ id: number }>(resolve => { finish = resolve }))
    const pending = queue.submitExplicitly(key, send)
    await expect(queue.submitExplicitly(key, send)).rejects.toBeInstanceOf(MutationInFlightError)
    expect(send).toHaveBeenCalledOnce()
    current = false
    finish(receipt)
    await expect(pending).rejects.toBeInstanceOf(MutationSessionChangedError)
    expect(queue.list()).toMatchObject([{ state: 'unconfirmed', attempts: 1 }])
  })

  it('rejects incomplete ACKs and retains the durable record', async () => {
    const storage = store()
    const queue = createPersistentMutationQueue({ accountId: 12, storage })
    queue.enqueueCheckout(9, key, fingerprint)
    await expect(queue.submitExplicitly(key, async () => ({ id: 0 }))).rejects.toThrow('order ID')
    expect(queue.list()[0].state).toBe('unconfirmed')
  })

  it('supports an update callback only on confirmed durable journal writes', async () => {
    const events: string[][] = []
    const queue = createPersistentMutationQueue({
      accountId: 12, storage: store(),
      onChange: items => events.push(items.map(item => item.state)),
    })
    queue.enqueueCheckout(9, key, fingerprint)
    await queue.submitExplicitly(key, async () => receipt)
    expect(events).toEqual([['queued'], ['unconfirmed'], []])
  })
  it('prevents a second order key for the same seller while an outcome is unconfirmed', async () => {
    const queue = createPersistentMutationQueue({ accountId: 7, storage: store() })
    queue.enqueueCheckout(2, 'first_order_key_123', '1:1')
    await expect(queue.submitExplicitly('first_order_key_123', async () => {
      throw new Error('gateway lost reply')
    })).rejects.toThrow('gateway lost reply')
    expect(() => queue.enqueueCheckout(2, 'second_order_key_456', '1:2')).toThrow(DurableMutationError)
    expect(queue.list()).toHaveLength(1)
    expect(queue.enqueueCheckout(3, 'other_seller_key_123', '5:1').sellerId).toBe(3)
  })

})