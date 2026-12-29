import { describe, expect, it, vi } from 'vitest'
import { IncompleteCartError, readMarketplaceCart } from './marketplaceCart'

const first = Array.from({ length: 200 }, (_, i) => ({ id: 500 - i }))
const current = () => true

describe('marketplace cart page contract', () => {
  it('keeps order and permits a known complete legacy response', async () => {
    expect(await readMarketplaceCart(async () => ({ items: first.slice(0, 199) }), current)).toEqual(first.slice(0, 199))
    const read = vi.fn(async (path: string) => path.includes('&cursor=')
      ? { items: [{ id: 300 }], nextCursor: null }
      : { items: first, nextCursor: 'opaque / cursor' })
    expect(await readMarketplaceCart(read, current)).toEqual([...first, { id: 300 }])
    expect(read.mock.calls.map(([path]) => path)).toEqual([
      '/api/marketplace/cart?limit=200',
      '/api/marketplace/cart?limit=200&cursor=opaque%20%2F%20cursor',
    ])
  })

  it.each([
    { items: [first[0]], nextCursor: null },
    { items: [{ id: 300 }], nextCursor: undefined },
    { items: first.map(x => ({ id: x.id - 200 })), nextCursor: 'next' },
    { items: [], nextCursor: null },
  ])('rejects an incomplete or inconsistent follow-up page', async second => {
    const read = vi.fn(async (path: string) => path.includes('&cursor=')
      ? second : { items: first, nextCursor: 'next' })
    await expect(readMarketplaceCart(read, current)).rejects.toBeInstanceOf(IncompleteCartError)
    expect(read).toHaveBeenCalledTimes(2)
  })
})
