/**
 * Explicit client-side write semantics, cross-checked against backend/cmd/feed
 * (2026-12-03). Do not infer idempotency from an HTTP verb or a request lock.
 *
 * A 503/timeout can happen AFTER the backend committed a write. The caller
 * must read authoritative state before allowing another toggle/create.
 */
export type MutationPolicy =
  | 'safe-read-retry'
  | 'idempotent-replay'
  | 'reconcile-only'
  | 'manual-review-required'

export type MutationContract = {
  policy: MutationPolicy
  /** GET path (or a GET collection requiring scoped inspection). */
  reconcilePath?: string
  /** This only describes observed backend enforcement, not user-level intent. */
  evidence: string
}

const postDetail = (id: string) => `/api/posts/${id}?comments=none`
const postComments = (id: string) => `/api/posts/${id}/comments?limit=10&sort=newest`
const storyList = '/api/stories?includeText=true'

/**
 * Unknown endpoints fail closed. Chat/MLS/outbox and signaling never inherit
 * Feed retry policies: they have their own domain-specific guarantees.
 */
export function mutationContract(method: string, pathname: string): MutationContract {
  const verb = method.toUpperCase()
  const path = pathname.split('?')[0]

  if (verb === 'GET' || verb === 'HEAD')
    return { policy: 'safe-read-retry', evidence: 'HTTP read without client-side mutation' }

  if (path === '/api/marketplace/orders' && verb === 'POST')
    return { policy: 'idempotent-replay', reconcilePath: '/api/marketplace/orders',
      evidence: 'backend/cmd/feed/marketplace.go: buyer_id + idempotency_key unique, reuses order ID; same key and account REQUIRED' }

  const post = /^\/api\/posts\/(\d+)$/.exec(path)
  const save = /^\/api\/posts\/(\d+)\/save$/.exec(path)
  const reaction = /^\/api\/posts\/(\d+)\/(?:like|reactions)$/.exec(path)
  const repost = /^\/api\/posts\/(\d+)\/repost$/.exec(path)
  const comments = /^\/api\/posts\/(\d+)\/comments$/.exec(path)
  const comment = /^\/api\/posts\/(\d+)\/comments\/(\d+)$/.exec(path)
  const commentLike = /^\/api\/posts\/(\d+)\/comments\/(\d+)\/like$/.exec(path)
  const story = /^\/api\/stories\/(\d+)$/.exec(path)
  const storyReaction = /^\/api\/stories\/(\d+)\/like$/.exec(path)
  const storyHighlight = /^\/api\/stories\/(\d+)\/highlight$/.exec(path)

  if (post && ['PATCH', 'DELETE'].includes(verb))
    return { policy: 'reconcile-only', reconcilePath: postDetail(post[1]),
      evidence: 'post edit is overwrite; delete returns 404 after an earlier success; never retry automatically after uncertain ACK' }

  if (save && verb === 'POST')
    return { policy: 'reconcile-only', reconcilePath: postDetail(save[1]),
      evidence: 'backend/cmd/feed/manage.go toggleSave DELETE/INSERT, identical POST reverses state on replay' }

  if (reaction && verb === 'POST')
    return { policy: 'reconcile-only', reconcilePath: postDetail(reaction[1]),
      evidence: 'backend/cmd/feed/reactions.go previous == emoji removes reaction; identical POST can undo success' }

  if (repost && ['POST', 'DELETE'].includes(verb))
    return { policy: 'reconcile-only', reconcilePath: postDetail(repost[1]),
      evidence: 'quick repost has unique index, quote repost can duplicate; DELETE is repeatable but response/state may differ' }

  if (comments && verb === 'POST')
    return { policy: 'manual-review-required', reconcilePath: postComments(comments[1]),
      evidence: 'backend/cmd/feed/main.go addComment INSERT without idempotency key; page may not prove a duplicate uniquely' }

  if (comment && ['PATCH', 'DELETE'].includes(verb))
    return { policy: 'reconcile-only', reconcilePath: postComments(comment[1]),
      evidence: 'backend/cmd/feed/manage.go edit/delete comment; authoritative page may be incomplete' }

  if (commentLike && ['PUT', 'DELETE'].includes(verb))
    return { policy: 'reconcile-only', reconcilePath: postComments(commentLike[1]),
      evidence: 'backend/cmd/feed/manage.go sets desired like state; refresh comment page before exposing confirmed result' }

  if (path === '/api/posts' && verb === 'POST')
    return { policy: 'manual-review-required', reconcilePath: '/api/posts?scope=mine&limit=20',
      evidence: 'backend/cmd/feed/main.go creates post without client idempotency key; matching content is not proof' }

  if (path === '/api/stories' && verb === 'POST')
    return { policy: 'manual-review-required', reconcilePath: storyList,
      evidence: 'backend/cmd/feed/main.go createStory INSERT without client idempotency key' }

  if (story && verb === 'DELETE')
    return { policy: 'reconcile-only', reconcilePath: storyList,
      evidence: 'backend/cmd/feed/main.go deleteStory returns 404 on second delete; GET list requires owner filter' }

  if (storyReaction && ['PUT', 'DELETE'].includes(verb))
    return { policy: 'reconcile-only', reconcilePath: `/api/stories/${storyReaction[1]}/like`,
      evidence: 'backend/cmd/feed/story_likes.go uses desired state but cannot assume client request ACK' }

  if (storyHighlight && ['PUT', 'DELETE'].includes(verb))
    return { policy: 'reconcile-only',
      evidence: 'owner story highlight state requires read of own highlights; endpoint has no idempotency key' }

  return { policy: 'manual-review-required',
    evidence: 'No verified backend-specific idempotency/reconciliation contract for this endpoint' }
}

/** An exact same-key replay is allowed ONLY where the backend enforces the key. */
export function mayReplayMutation(
  method: string,
  path: string,
  options: { sameAccount: boolean; sameKey: boolean; samePayload: boolean; key?: string },
): boolean {
  const contract = mutationContract(method, path)
  return contract.policy === 'idempotent-replay' && options.sameAccount && options.sameKey && options.samePayload &&
    typeof options.key === 'string' && /^[A-Za-z0-9_-]{8,100}$/.test(options.key)
}
