import { describe, expect, it, vi } from 'vitest'
import { withCheckoutExecutionLock } from './checkoutExecutionLock'
import { MutationInFlightError } from './persistentMutationQueue'

describe('checkout execution lock', () => {
  it('serializes across independent components in one document and releases on success', async () => {
    let release!: () => void
    const request = vi.fn(async () => new Promise<number>(resolve => { release = () => resolve(1) }))
    const first = withCheckoutExecutionLock(1, 9, request)
    await expect(withCheckoutExecutionLock(1, 9, request)).rejects.toBeInstanceOf(MutationInFlightError)
    expect(request).toHaveBeenCalledOnce()
    release()
    await expect(first).resolves.toBe(1)
    await expect(withCheckoutExecutionLock(1, 9, async () => 2)).resolves.toBe(2)
  })

  it('allows different sellers and accounts without leaking locks', async () => {
    let release!: () => void
    const old = withCheckoutExecutionLock(5, 7, () => new Promise<void>(resolve => { release = resolve }))
    await expect(withCheckoutExecutionLock(5, 8, async () => 'seller')).resolves.toBe('seller')
    await expect(withCheckoutExecutionLock(6, 7, async () => 'account')).resolves.toBe('account')
    release()
    await old
  })

  it('uses the browser Web Locks request for cross-tab coordination where available', async () => {
    const requested: string[] = []
    const webLocks = { request: async <T,>(name: string, callback: () => Promise<T>): Promise<T> => {
      requested.push(name)
      return callback()
    } }
    const operation = vi.fn(async () => 55)
    const response = await withCheckoutExecutionLock(15, 21, operation, webLocks)
    expect(response).toBe(55)
    expect(requested).toEqual(['chatnet:checkout:15:21'])
    expect(operation).toHaveBeenCalledOnce()
  })

  it('releases after failure and validates account/seller scope', async () => {
    await expect(withCheckoutExecutionLock(4, 8, async () => { throw new Error('network') })).rejects.toThrow('network')
    await expect(withCheckoutExecutionLock(4, 8, async () => true)).resolves.toBe(true)
    await expect(withCheckoutExecutionLock(0, 8, async () => 1)).rejects.toThrow('Invalid checkout lock scope')
  })
})