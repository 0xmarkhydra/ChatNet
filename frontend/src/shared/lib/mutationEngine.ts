import { createMutationCoordinator, type OptimisticMutation } from './mutationCoordinator'
import { mutationContract } from './mutationPolicy'
import type { ApiRequest } from '../types/api'
import { createFeedCreateRequest } from './feedCreateReplay'
import { createBrowserFeedJournal, feedJournalEnabled } from './feedCreateJournal'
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
 * Feed/Story uses in-memory mutation by default, with a gated durable path.
 * Default is no replay; only an explicitly enabled Feed create can resend once.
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

  // Opt in only on a deployment with the verified Feed receipt migration.
  // A key identifies this submission, not its content or the UI lock.
  // Same-request replay is separately gated; no durable or scheduled replay.
  function runFeedCreate<T>(key: string, plan: Omit<OptimisticMutation<T>, 'request'> & {
    request: (idempotencyKey: string | undefined, withReplay: (request: ApiRequest) => ApiRequest) => Promise<T>
    feedScope?: { accountId: number; sessionId: string }
  }): Promise<T> {
    return runOptimistic(key, {
      ...plan,
      request: () => {
        const idempotencyKey = import.meta.env.VITE_FEED_CREATE_IDEMPOTENCY === '1' ? crypto.randomUUID() : undefined
        const replayEnabled = import.meta.env.VITE_FEED_CREATE_REPLAY === '1'
        const current = () => isCurrent() && (!plan.isCurrent || plan.isCurrent())
        return plan.request(idempotencyKey, request => {
          if (!feedJournalEnabled()) return createFeedCreateRequest(request, idempotencyKey, replayEnabled, current)
          return async (path, init) => {
            const scope = plan.feedScope
            if (!scope || !idempotencyKey || typeof init?.body !== 'string' ||
                new Headers(init.headers).get('Idempotency-Key') !== idempotencyKey || init.method !== 'POST')
              throw new Error('Invalid durable Feed request')
            const journal = createBrowserFeedJournal(scope.accountId, scope.sessionId, current)
            await journal.enqueue(path, idempotencyKey, init.body)
            return journal.submit(idempotencyKey, request)
          }
        })
      },
    })
  }

  async function submitFeedRecovery(key: string, plan: {
    accountId: number
    sessionId: string
    request: ApiRequest
    reconcile: (response: Response) => void | Promise<void>
    isCurrent: () => boolean
  }): Promise<Response> {
    const current = () => isCurrent() && plan.isCurrent()
    if (!current()) throw new MutationSessionChangedError()
    if (import.meta.env.VITE_FEED_CREATE_REPLAY !== '1') throw new Error('Feed recovery disabled')
    // Reuse the stored intent and keep reconciliation inside the journal lock.
    return createBrowserFeedJournal(plan.accountId, plan.sessionId, current)
      .submit(key, plan.request, plan.reconcile)
  }

  return { runOptimistic, runFeedCreate, submitFeedRecovery, reconcile, isPending: (key: string) => coordinator.isPending(key) }
}

/**
 * One safe facade for the app's three mutation paths:
 * - immediate optimistic preview/rollback for reversible local UI state
 * - read-only reconciliation for uncertain non-idempotent writes
 * - explicit durable submission ONLY for backend-verified checkout intents
 *
 * Callers own the domain-specific cache changes and server response validation.
 * No retry is enabled by default, and no interval or online listener is installed.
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
