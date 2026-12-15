import { MutationInFlightError } from './persistentMutationQueue'

type WebLockManager = {
  request: <T>(name: string, callback: () => Promise<T>) => Promise<T>
}

// One document can render multiple instances of a feature (or instantiate
// multiple queues). Keep the entire checkout intent creation + POST atomic
// per buyer/seller, rather than only locking the HTTP request.
const localCheckoutLocks = new Set<string>()

export async function withCheckoutExecutionLock<T>(
  buyerId: number,
  sellerId: number,
  action: () => Promise<T>,
  lockManager?: WebLockManager | null,
): Promise<T> {
  if (!Number.isSafeInteger(buyerId) || buyerId <= 0 ||
      !Number.isSafeInteger(sellerId) || sellerId <= 0)
    throw new Error('Invalid checkout lock scope')
  const name = `chatnet:checkout:${buyerId}:${sellerId}`
  if (localCheckoutLocks.has(name)) throw new MutationInFlightError()
  localCheckoutLocks.add(name)
  try {
    // Web Locks is the only browser-standard atomic coordination primitive
    // across tabs. The local fallback protects this JS realm only, and does
    // NOT establish cross-tab exactly-once without Web Locks.
    if (lockManager) return await lockManager.request(name, action)
    return await action()
  } finally {
    localCheckoutLocks.delete(name)
  }
}
