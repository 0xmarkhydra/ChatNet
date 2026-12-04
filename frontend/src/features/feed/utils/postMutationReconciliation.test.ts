import { expect, it, vi } from 'vitest'
import {
  isUncertainPostMutationFailure, PostMutationHttpError,
  readAuthoritativePostAfterFailure,
} from './postMutationReconciliation'

it('classifies gateway/network loss as uncertain, but normal 4xx rejection as confirmed failure', () => {
  expect(isUncertainPostMutationFailure(new TypeError('offline'))).toBe(true)
  expect(isUncertainPostMutationFailure(new PostMutationHttpError(503, 'timeout'))).toBe(true)
  expect(isUncertainPostMutationFailure(new PostMutationHttpError(408, 'timeout'))).toBe(true)
  expect(isUncertainPostMutationFailure(new PostMutationHttpError(500, 'internal'))).toBe(true)
  expect(isUncertainPostMutationFailure(new PostMutationHttpError(400, 'bad input'))).toBe(false)
  expect(isUncertainPostMutationFailure(new PostMutationHttpError(401, 'login'))).toBe(false)
  expect(isUncertainPostMutationFailure(new PostMutationHttpError(403, 'forbidden'))).toBe(false)
})

it('only GETs authoritative state and never retries the ambiguous write', async () => {
  const request = vi.fn(async () => Response.json({
    id: 27, author: 'alice', content: 'test', liked: true, likes: 5, saved: true, comments: [],
  }))
  const data = await readAuthoritativePostAfterFailure(request, 27)
  expect(data).toMatchObject({ id: 27, liked: true, saved: true })
  expect(request).toHaveBeenCalledOnce()
  expect(request).toHaveBeenCalledWith('/api/posts/27?comments=none', { cache: 'no-store' })
})

it('fails closed on GET rejection, response from another post, and incomplete counters', async () => {
  const failed = vi.fn(async () => { throw new TypeError('offline') })
  expect(await readAuthoritativePostAfterFailure(failed, 27)).toBeNull()
  const wrongPost = vi.fn(async () => Response.json({ id: 9, author: 'alice', liked: true, likes: 4 }))
  expect(await readAuthoritativePostAfterFailure(wrongPost, 27)).toBeNull()
  const incomplete = vi.fn(async () => Response.json({ id: 27, author: 'alice', liked: true }))
  expect(await readAuthoritativePostAfterFailure(incomplete, 27)).toBeNull()
  const unauthorized = vi.fn(async () => Response.json({ error: 'unauthorized' }, { status: 403 }))
  expect(await readAuthoritativePostAfterFailure(unauthorized, 27)).toBeNull()
})
