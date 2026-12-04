import { createMutationCoordinator, type OptimisticMutation } from './mutationCoordinator'
import { mutationContract } from './mutationPolicy'
import { createPersistentMutationQueue, MutationSessionChangedError } from './persistentMutationQueue'

type QueueOptions = Parameters<typeof createPersistentMutationQueue>[0]
type ReconcilePlan<T> = {
  method: string
  path: string
  /** Only an authoritative GET is permitted here, never a mutation replay. */
  read: (path: string) => Promise<T>
  commit: (value: T) => void
  isCurrent?: () => boolean
}

/**
 * In-memory mutation path for Feed/Story: no persistent journal is created.
 * This never retries ambiguous writes or promotes them to durable replay.
 */
export function createSessionMutationEngine(isCurrent: () => boolean = () => true) {
  const coordinator = createMutationCoordinator()

  async function reconcile<T>(plan: ReconcilePlan<T>): Promise<T> {
    const contract = mutationContract(plan.method, plan.path)
    if (contract.policy !== 'reconcile-only' || !contract.reconcilePath)
      throw new Error('No authoritative read contract for this mutation')
    if (!isCurrent() || (plan.isCurrent && !plan.isCurrent()))
      throw new MutationSessionChangedError()
    return coordinator.run('reconcile:' + plan.method + ':' + plan.path, {
      preview: () => {},
      request: () => plan.read(contract.reconcilePath!),
      commit: value => {
        if (!isCurrent() || (plan.isCurrent && !plan.isCurrent()))
          throw new MutationSessionChangedError()
        plan.commit(value)
      },
      rollback: () => {},
      isCurrent: () => isCurrent() && (!plan.isCurrent || plan.isCurrent()),
    })
  }

  function runOptimistic<T>(key: string, plan: OptimisticMutation<T>): Promise<T> {
    return coordinator.run(key, {
      ...plan,
      isCurrent: () => isCurrent() && (!plan.isCurrent || plan.isCurrent()),
    })
  }

  return { runOptimistic, reconcile, isPending: (key: string) => coordinator.isPending(key) }
}

/**
 * One safe facade for the app's three mutation paths:
 * - immediate optimistic preview/rollback for reversible local UI state
 * - read-only reconciliation for uncertain non-idempotent writes
 * - explicit durable submission ONLY for backend-verified checkout intents
 *
 * Callers own the domain-specific cache changes and server response validation.
 * No automatic network retry, interval or online listener is installed.
 */
export function createMutationEngine(options: QueueOptions) {
  const session = createSessionMutationEngine(() => options.isCurrent?.() ?? true)
  const durable = createPersistentMutationQueue(options)

  return {
    ...session,
    listPending: durable.list,
    queueCheckout: durable.enqueueCheckout,
    submitCheckoutExplicitly: durable.submitExplicitly,
    isPending: (key: string) => session.isPending(key) || durable.isPending(key),
  }
}