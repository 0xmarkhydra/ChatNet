import type { ApiRequest } from '../../../shared/types/api'
import type { Post } from '../types'

/**
 * HTTP rejection with a known 4xx response can be treated differently from
 * network errors/503/timeouts. Any unknown error is potentially committed.
 */
export class PostMutationHttpError extends Error {
  constructor(readonly status: number, message: string) {
    super(message)
    this.name = 'PostMutationHttpError'
  }
}

export function isUncertainPostMutationFailure(error: unknown): boolean {
  return !(error instanceof PostMutationHttpError) || error.status >= 500 ||
    error.status === 408 || error.status === 429
}

/**
 * Re-read the server state after an ACK was lost. A read is safe to repeat;
 * we NEVER re-issue the ambiguous POST/toggle. Fail closed on malformed data,
 * authorization changes, or a failed GET.
 */
export async function readAuthoritativePostAfterFailure(
  request: ApiRequest,
  id: number,
): Promise<Post | null> {
  try {
    const response = await request(`/api/posts/${id}?comments=none`, { cache: 'no-store' })
    if (!response.ok) return null
    const value = await response.json() as Partial<Post> | null
    if (!value || value.id !== id || typeof value.author !== 'string') return null
    if (typeof value.liked !== 'boolean' || !Number.isFinite(value.likes)) return null
    return value as Post
  } catch {
    return null
  }
}
