/**
 * A small in-memory coordinator for reversible server mutations.
 *
 * Preview is synchronous; commit and rollback operate on the latest state
 * through caller-owned state setters. This deliberately does NOT retry requests:
 * a timed-out POST/toggle might already have committed server-side.
 * Persisted replay is only safe when a backend idempotency contract exists.
 */
export type OptimisticMutation<T> = {
  preview: () => void
  request: () => Promise<T>
  commit: (value: T) => void
  rollback: (error: unknown) => void
  isCurrent?: () => boolean
}

export class MutationAlreadyPendingError extends Error {
  constructor(key: string) {
    super(`Mutation already pending: ${key}`)
    this.name = 'MutationAlreadyPendingError'
  }
}

export class MutationScopeExpiredError extends Error {
  constructor() {
    super('Mutation scope expired')
    this.name = 'MutationScopeExpiredError'
  }
}

export function createMutationCoordinator() {
  const pending = new Map<string, Promise<unknown>>()

  function run<T>(key: string, plan: OptimisticMutation<T>): Promise<T> {
    if (pending.has(key)) return Promise.reject(new MutationAlreadyPendingError(key))
    if (plan.isCurrent && !plan.isCurrent()) return Promise.reject(new MutationScopeExpiredError())

    // Render optimistic changes before the first network await.
    try { plan.preview() } catch (error) { return Promise.reject(error) }

    const operation = (async () => {
      try {
        const value = await plan.request()
        if (plan.isCurrent && !plan.isCurrent()) throw new MutationScopeExpiredError()
        plan.commit(value)
        return value
      } catch (error) {
        // Do not leak a former account's response/rollback into a new session.
        if (!plan.isCurrent || plan.isCurrent()) plan.rollback(error)
        throw error
      }
    })()

    pending.set(key, operation)
    const release = () => {
      if (pending.get(key) === operation) pending.delete(key)
    }
    void operation.then(release, release)
    return operation
  }

  return { run, isPending: (key: string) => pending.has(key), size: () => pending.size }
}
