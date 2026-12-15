import { describe, expect, it, vi } from 'vitest'
import { readStoryReferences } from './stories'

describe('Story reference lookups', () => {
  it('requests exact deduplicated IDs in batches of 50, including IDs outside the first 100', async () => {
    const ids = Array.from({ length: 121 }, (_, index) => index + 1)
    const request = vi.fn(async (path: string) => {
      const requested = new URL(path, 'https://test.invalid').searchParams.get('ids')!.split(',').map(Number)
      return Response.json([...requested.map(id => ({ id })), { id: 999 }])
    })
    const signal = new AbortController().signal
    const result = await readStoryReferences(request, [...ids, 1, 121, -1, NaN], signal)
    expect(request).toHaveBeenCalledTimes(3)
    expect(request.mock.calls.map(([path]) => new URL(path, 'https://test.invalid').searchParams.get('ids')!.split(',').length)).toEqual([50, 50, 21])
    expect(result.map(item => item.id)).toEqual(ids)
  })
  it('rejects failed batches instead of retaining stale previews', async () => {
    const request = vi.fn(async () => new Response(null, { status: 403 }))
    await expect(readStoryReferences(request, [1], new AbortController().signal)).rejects.toThrow()
  })
  it('does not request anything after cancellation', async () => {
    const controller = new AbortController()
    controller.abort()
    const request = vi.fn(async () => Response.json([]))
    await expect(readStoryReferences(request, [1], controller.signal)).rejects.toThrow()
    expect(request).not.toHaveBeenCalled()
  })
})
