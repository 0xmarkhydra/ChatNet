import { describe, expect, it, vi } from 'vitest'
import { ApiRequestError } from './apiErrors'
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

  it.each([201, 401, 1000])('persists a %i-line cart within the journal cap', async count => {
    const storage = store()
    const fingerprint = Array.from({ length: count }, (_, i) => `${i + 1}:1`).join('|')
    expect(fingerprint.length).toBeGreaterThan(500)
    const first = createPersistentMutationQueue({ accountId: 12, storage })
    first.enqueueCheckout(9, key, fingerprint)
    const reopened = createPersistentMutationQueue({ accountId: 12, storage })
    expect(reopened.list()[0].fingerprint).toBe(fingerprint)
    const request = vi.fn(async (row: { fingerprint: string; idempotencyKey: string }) => {
      expect(row.fingerprint).toBe(fingerprint)
      expect(row.idempotencyKey).toBe(key)
      return receipt
    })
    await expect(reopened.submitExplicitly(key, request)).resolves.toEqual(receipt)
    expect(request).toHaveBeenCalledOnce()
    expect(reopened.list()).toEqual([])
  })

  it('fails closed at the existing total journal size instead of sending an oversized cart', () => {
    const storage = store()
    const queue = createPersistentMutationQueue({ accountId: 12, storage })
    queue.enqueueCheckout(9, key, fingerprint)
    const before = storage.getItem('chatnet:mutation-queue:v1:12')
    const oversized = Array.from({ length: 5000 }, (_, i) => `${100000000000000 + i}:99`).join('|')
    expect(oversized.length).toBeGreaterThan(32_000)
    expect(() => queue.enqueueCheckout(10, 'large_cart_12345', oversized)).toThrow(DurableMutationError)
    expect(storage.getItem('chatnet:mutation-queue:v1:12')).toBe(before)
  })


  it.each(['cart changed', 'invalid cart or price unit mismatch', 'product unavailable'])(
    'releases only a definitive cart conflict: %s', async message => {
      const queue = createPersistentMutationQueue({ accountId: 12, storage: store() })
      queue.enqueueCheckout(9, key, fingerprint)
      queue.enqueueCheckout(10, 'other_checkout_123', '2:1')
      const rejected = new ApiRequestError('http', message, 409)
      const clear = vi.fn()
      await expect(queue.submitExplicitly(key, async () => { throw rejected }, clear)).rejects.toBe(rejected)
      expect(clear).toHaveBeenCalledOnce()
      expect(queue.list().map(row => row.sellerId)).toEqual([10])
      expect(queue.enqueueCheckout(9, 'new_checkout_123', '1:3').idempotencyKey).toBe('new_checkout_123')
    },
  )

  it.each([
    new ApiRequestError('http', 'checkout key already used', 409),
    new ApiRequestError('http', 'unknown conflict', 409),
    new ApiRequestError('http', 'product unavailable', 503),
    new Error('cart changed'),
  ])('preserves journal on non-authoritative failures: %s', async failure => {
    const queue = createPersistentMutationQueue({ accountId: 12, storage: store() })
    queue.enqueueCheckout(9, key, fingerprint)
    const clear = vi.fn()
    await expect(queue.submitExplicitly(key, async () => { throw failure }, clear)).rejects.toBe(failure)
    expect(clear).not.toHaveBeenCalled()
    expect(queue.list()).toMatchObject([{ id: key, state: 'unconfirmed' }])
    expect(() => queue.enqueueCheckout(9, 'new_checkout_123', '1:3')).toThrow(DurableMutationError)
  })

  it('keeps journal if companion intent cannot be cleared or session changes', async () => {
    const storage = store()
    let current = true
    const queue = createPersistentMutationQueue({ accountId: 12, storage, isCurrent: () => current })
    queue.enqueueCheckout(9, key, fingerprint)
    const rejected = new ApiRequestError('http', 'cart changed', 409)
    const clear = vi.fn(() => { throw new Error('storage failure') })
    await expect(queue.submitExplicitly(key, async () => { throw rejected }, clear)).rejects.toThrow('storage failure')
    expect(queue.list()).toMatchObject([{ id: key, state: 'unconfirmed' }])
    const stale = vi.fn()
    await expect(queue.submitExplicitly(key, async () => { current = false; throw rejected }, stale)).rejects.toBeInstanceOf(MutationSessionChangedError)
    expect(stale).not.toHaveBeenCalled()
    expect(queue.list()).toMatchObject([{ id: key, state: 'unconfirmed' }])
  })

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

  it('serializes two independent queue instances submitting the same account and seller', async () => {
    const storage = store()
    const first = createPersistentMutationQueue({ accountId: 28, storage })
    const second = createPersistentMutationQueue({ accountId: 28, storage })
    first.enqueueCheckout(3, 'seller_lock_1234', '5:1')
    let finish!: (value: { id: number }) => void
    const outbound = vi.fn(() => new Promise<{ id: number }>(resolve => { finish = resolve }))
    const pending = first.submitExplicitly('seller_lock_1234', outbound)
    await expect(second.submitExplicitly('seller_lock_1234', outbound))
      .rejects.toBeInstanceOf(MutationInFlightError)
    expect(outbound).toHaveBeenCalledTimes(1)
    finish({ id: 51 })
    await expect(pending).resolves.toEqual({ id: 51 })
    expect(first.list()).toEqual([])
  })

  it('releases the seller lock after failed persistence so an explicit retry can succeed', async () => {
    const storage = store()
    const first = createPersistentMutationQueue({ accountId: 31, storage })
    first.enqueueCheckout(8, 'persist_lock_1234', '9:1')
    let blocked = true
    const wrapped = { ...storage, setItem: (key: string, value: string) => {
      if (blocked) throw new Error('quota')
      storage.setItem(key, value)
    } }
    const failing = createPersistentMutationQueue({ accountId: 31, storage: wrapped })
    const send = vi.fn(async () => ({ id: 52 }))
    await expect(failing.submitExplicitly('persist_lock_1234', send))
      .rejects.toBeInstanceOf(DurableMutationError)
    blocked = false
    await expect(failing.submitExplicitly('persist_lock_1234', send)).resolves.toEqual({ id: 52 })
    expect(send).toHaveBeenCalledOnce()
  })

  it('survives server commit with a lost ACK and retries only on explicit user action with the original key', async () => {
    const storage = store()
    const queue = createPersistentMutationQueue({ accountId: 55, storage })
    const key = 'committed_no_ack_55'
    queue.enqueueCheckout(7, key, '11:2')
    const orders = new Map<string, number>()
    const send = vi.fn(async (row: { idempotencyKey: string }) => {
      if (!orders.has(row.idempotencyKey)) orders.set(row.idempotencyKey, 801)
      if (send.mock.calls.length === 1) throw new TypeError('connection dropped after commit')
      return { id: orders.get(row.idempotencyKey)! }
    })
    await expect(queue.submitExplicitly(key, send)).rejects.toThrow('connection dropped')
    expect(queue.list()).toMatchObject([{ idempotencyKey: key, state: 'unconfirmed', attempts: 1 }])
    const restored = createPersistentMutationQueue({ accountId: 55, storage })
    expect(orders.size).toBe(1)
    expect(send).toHaveBeenCalledOnce() // no replay during app restart
    expect(restored.list()).toHaveLength(1)
    await expect(restored.submitExplicitly(key, send)).resolves.toEqual({ id: 801 })
    expect(send).toHaveBeenCalledTimes(2)
    expect(orders.size).toBe(1)
    expect(restored.list()).toEqual([])
  })

  it('does not report confirmed success if ACK was received but durable removal failed', async () => {
    const storage = store()
    const key = 'ack_remove_failed_55'
    const queue = createPersistentMutationQueue({ accountId: 56, storage })
    queue.enqueueCheckout(9, key, '4:1')
    let failRemove = true
    const broken = createPersistentMutationQueue({
      accountId: 56,
      storage: {
        getItem: storage.getItem,
        setItem: storage.setItem,
        removeItem: name => {
          if (failRemove) throw new Error('disk unavailable')
          storage.removeItem(name)
        },
      },
    })
    const send = vi.fn(async () => ({ id: 802 }))
    await expect(broken.submitExplicitly(key, send)).rejects.toBeInstanceOf(DurableMutationError)
    expect(send).toHaveBeenCalledOnce()
    expect(queue.list()).toMatchObject([{ state: 'unconfirmed' }])
    failRemove = false
    await expect(broken.submitExplicitly(key, send)).resolves.toEqual({ id: 802 })
    expect(send).toHaveBeenCalledTimes(2)
    expect(queue.list()).toEqual([])
  })

  it('never sends while offline, even if the request was previously unconfirmed', async () => {
    let online = true
    const storage = store()
    const key = 'offline_then_retry_77'
    const queue = createPersistentMutationQueue({ accountId: 77, storage, isOnline: () => online })
    queue.enqueueCheckout(12, key, '21:1')
    const send = vi.fn(async () => { throw new Error('timeout') })
    await expect(queue.submitExplicitly(key, send)).rejects.toThrow('timeout')
    online = false
    await expect(queue.submitExplicitly(key, send)).rejects.toBeInstanceOf(MutationNotOnlineError)
    expect(send).toHaveBeenCalledOnce()
    expect(queue.list()).toMatchObject([{ state: 'unconfirmed', attempts: 1 }])
  })

})
