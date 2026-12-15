import type { ApiRequest } from '../types/api'
import { MutationScopeExpiredError } from './mutationCoordinator'

/**
 * One bounded same-key resend, only for the three Feed create routes.
 * Enable only after verifying the deployed backend receipt contract.
 * Never recapture location, upload media again or rebuild the payload.
 */
export function createFeedCreateRequest(request: ApiRequest, key: string | undefined, enabled: boolean, isCurrent: () => boolean): ApiRequest {
  return async (path, init) => {
    if (!isCurrent()) throw new MutationScopeExpiredError()
    const headers = new Headers(init?.headers)
    const eligible = enabled && key !== undefined && /^[A-Za-z0-9_-]{22,100}$/.test(key)
      && headers.get('Idempotency-Key') === key && init?.method === 'POST'
      && (path === '/api/posts' || path === '/api/stories' || /^\/api\/posts\/[1-9]\d*\/comments$/.test(path))
      && typeof init.body === 'string' && !init.signal
    if (!eligible) return request(path, init)

    // The serialized body is immutable and each send receives a fresh header copy.
    const snapshot = { ...init, body: init.body }
    const send = () => request(path, { ...snapshot, headers: new Headers(headers) })
    const first = await send()
    if (![502, 503, 504].includes(first.status) || first.headers.has('Retry-After')) return first
    if (!isCurrent()) throw new MutationScopeExpiredError()

    // A rejection of the second attempt does not prove the first never committed.
    // Preserve the original ambiguous result so callers retain the draft.
    try {
      const replay = await send()
      return replay.ok ? replay : first
    } catch {
      return first
    }
  }
}
