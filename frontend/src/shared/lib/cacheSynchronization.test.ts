import { describe, expect, it, vi } from 'vitest'
import { attachCacheRevalidation, createCacheSynchronizer } from './cacheSynchronization'

const deferred = <T,>() => {
  let resolve!: (value: T) => void
  let reject!: (reason: unknown) => void
  const promise = new Promise<T>((yes, no) => { resolve = yes; reject = no })
  return { promise, resolve, reject }
}

describe('session-scoped read-only cache synchronizer', () => {
  it('coalesces simultaneous events and only applies the authoritative snapshot once', async () => {
    const pending = deferred<{ number: number }>()
    const read = vi.fn(() => pending.promise)
    const apply = vi.fn()
    const controller = createCacheSynchronizer({ read, apply, isCurrent: () => true })
    const first = controller.synchronize('online')
    const second = controller.synchronize('visible')
    expect(read).toHaveBeenCalledOnce()
    pending.resolve({ number: 3 })
    expect(await first).toBe(true)
    expect(await second).toBe(true)
    expect(apply).toHaveBeenCalledExactlyOnceWith({ number: 3 })
  })

  it('discards delayed old GET after a newer mutation or network refresh', async () => {
    const old = deferred<number>()
    const current = deferred<number>()
    const read = vi.fn()
      .mockImplementationOnce(() => old.promise)
      .mockImplementationOnce(() => current.promise)
    const apply = vi.fn()
    const sync = createCacheSynchronizer({ read, apply, isCurrent: () => true })
    const first = sync.synchronize('initial')
    const release = sync.beginMutation()
    sync.requestRevalidation('online')
    release()
    const second = sync.synchronize('manual')
    old.resolve(1)
    current.resolve(2)
    expect(await first).toBe(false)
    expect(await second).toBe(true)
    expect(apply).toHaveBeenCalledExactlyOnceWith(2)
    expect(read).toHaveBeenCalledTimes(2)
  })

  it('reconnection supersedes an older in-flight GET even when the transport ignores abort', async () => {
    const old = deferred<number>()
    const next = deferred<number>()
    const read = vi.fn().mockImplementationOnce(() => old.promise)
      .mockImplementationOnce(() => next.promise)
    const apply = vi.fn()
    const sync = createCacheSynchronizer({ read, apply, isCurrent: () => true })
    const first = sync.synchronize('initial')
    sync.requestRevalidation('online')
    expect(read).toHaveBeenCalledTimes(2)
    next.resolve(12)
    old.resolve(1)
    expect(await first).toBe(false)
    await Promise.resolve()
    expect(apply).toHaveBeenCalledExactlyOnceWith(12)
  })

  it('does not fetch while offline or mutate a new account from a late response', async () => {
    let online = false
    let current = true
    const response = deferred<number>()
    const read = vi.fn(() => response.promise)
    const apply = vi.fn()
    const sync = createCacheSynchronizer({
      read, apply, isCurrent: () => current, isOnline: () => online,
    })
    expect(await sync.synchronize('online')).toBe(false)
    expect(read).not.toHaveBeenCalled()
    online = true
    const pending = sync.synchronize('manual')
    current = false
    response.resolve(3)
    expect(await pending).toBe(false)
    expect(apply).not.toHaveBeenCalled()
  })

  it('does not clear existing cache when the network read errors', async () => {
    const onError = vi.fn()
    const apply = vi.fn()
    const sync = createCacheSynchronizer({
      read: vi.fn(async () => { throw new Error('network unreachable') }),
      apply, isCurrent: () => true, onError,
    })
    expect(await sync.synchronize('online')).toBe(false)
    expect(onError).toHaveBeenCalledOnce()
    expect(apply).not.toHaveBeenCalled()
  })

  it('retries after a synchronous failure in the read adapter', async () => {
    const read = vi.fn<() => Promise<number>>()
      .mockImplementationOnce(() => { throw new Error('read unavailable') })
      .mockResolvedValueOnce(7)
    const apply = vi.fn()
    const onError = vi.fn()
    const sync = createCacheSynchronizer({ read, apply, isCurrent: () => true, onError })
    expect(await sync.synchronize('initial')).toBe(false)
    expect(onError).toHaveBeenCalledOnce()
    expect(apply).not.toHaveBeenCalled()
    expect(await sync.synchronize('manual')).toBe(true)
    expect(read).toHaveBeenCalledTimes(2)
    expect(apply).toHaveBeenCalledExactlyOnceWith(7)
  })

  it('defers reads behind active mutation; duplicate release does not repeat GET', async () => {
    const read = vi.fn(async () => 5)
    const apply = vi.fn()
    const sync = createCacheSynchronizer({ read, apply, isCurrent: () => true })
    const release = sync.beginMutation()
    sync.requestRevalidation('online')
    sync.requestRevalidation('visible')
    expect(await sync.synchronize('storage')).toBe(false)
    expect(read).not.toHaveBeenCalled()
    release()
    release()
    await Promise.resolve()
    expect(read).toHaveBeenCalledOnce()
    expect(apply).toHaveBeenCalledExactlyOnceWith(5)
  })

  it('abort and disposal reject old callbacks, without scheduling another GET', async () => {
    const waiting = deferred<number>()
    const apply = vi.fn()
    const sync = createCacheSynchronizer({
      read: () => waiting.promise, apply, isCurrent: () => true,
    })
    const pending = sync.synchronize('initial')
    sync.dispose()
    sync.requestRevalidation('online')
    waiting.resolve(10)
    expect(await pending).toBe(false)
    expect(apply).not.toHaveBeenCalled()
  })

  it('binds online/visibility/account-key storage events and cleans up listeners', () => {
    const events = new EventTarget()
    const visibility = new EventTarget()
    const reasons: string[] = []
    let visible = false
    let online = false
    const unsubscribe = attachCacheRevalidation({
      events, visibility, storageKeyPrefix: 'chatnet:mutation-queue:v1:25',
      isVisible: () => visible, isOnline: () => online,
      onRevalidate: reason => { reasons.push(reason) },
    })
    events.dispatchEvent(new Event('online'))
    visibility.dispatchEvent(new Event('visibilitychange'))
    expect(reasons).toEqual([])
    online = true
    events.dispatchEvent(new Event('online'))
    visible = true
    visibility.dispatchEvent(new Event('visibilitychange'))
    const irrelevant = new Event('storage') as StorageEvent
    Object.defineProperty(irrelevant, 'key', { value: 'chatnet:mutation-queue:v1:26' })
    events.dispatchEvent(irrelevant)
    const adjacent = new Event('storage') as StorageEvent
    Object.defineProperty(adjacent, 'key', { value: 'chatnet:mutation-queue:v1:251' })
    events.dispatchEvent(adjacent)
    const relevant = new Event('storage') as StorageEvent
    Object.defineProperty(relevant, 'key', { value: 'chatnet:mutation-queue:v1:25' })
    events.dispatchEvent(relevant)
    expect(reasons).toEqual(['online', 'visible', 'storage'])
    unsubscribe()
    events.dispatchEvent(new Event('online'))
    expect(reasons).toHaveLength(3)
  })
  it('coalesces 100 visibility events into one GET while the server response is pending', async () => {
    const pending = deferred<number>()
    const read = vi.fn(() => pending.promise)
    const apply = vi.fn()
    const sync = createCacheSynchronizer({ read, apply, isCurrent: () => true })
    for (let i = 0; i < 100; i++) sync.requestRevalidation('visible')
    expect(read).toHaveBeenCalledOnce()
    pending.resolve(9)
    await Promise.resolve()
    await Promise.resolve()
    expect(apply).toHaveBeenCalledOnce()
    expect(apply).toHaveBeenCalledWith(9)
  })

  it('coalesces duplicate online events instead of creating a GET storm', async () => {
    const pending = deferred<number>()
    const read = vi.fn(() => pending.promise)
    const apply = vi.fn()
    const sync = createCacheSynchronizer({ read, apply, isCurrent: () => true })
    for (let i = 0; i < 100; i++) sync.requestRevalidation('online')
    expect(read).toHaveBeenCalledOnce()
    pending.resolve(31)
    await Promise.resolve()
    await Promise.resolve()
    expect(apply).toHaveBeenCalledExactlyOnceWith(31)
  })

  it('cleans up 100 mounted listener sets without residual callbacks', () => {
    const events = new EventTarget()
    const visibility = new EventTarget()
    const revalidate = vi.fn()
    for (let i = 0; i < 100; i++) {
      const dispose = attachCacheRevalidation({
        events, visibility,
        storageKeyPrefix: 'chatnet:mutation-queue:v1:42',
        onRevalidate: revalidate,
      })
      dispose()
      dispose()
    }
    events.dispatchEvent(new Event('online'))
    visibility.dispatchEvent(new Event('visibilitychange'))
    expect(revalidate).not.toHaveBeenCalled()
  })

  it('holds revalidation until every overlapping mutation is released', async () => {
    const read = vi.fn(async () => 4)
    const apply = vi.fn()
    const sync = createCacheSynchronizer({ read, apply, isCurrent: () => true })
    const first = sync.beginMutation()
    const second = sync.beginMutation()
    sync.requestRevalidation('online')
    first()
    await Promise.resolve()
    expect(read).not.toHaveBeenCalled()
    second()
    await Promise.resolve()
    expect(read).toHaveBeenCalledOnce()
    expect(apply).toHaveBeenCalledWith(4)
  })

})
