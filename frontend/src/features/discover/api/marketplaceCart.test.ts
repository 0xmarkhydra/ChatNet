import { describe, expect, it, vi } from 'vitest'
import { IncompleteCartError, readMarketplaceCart } from './marketplaceCart'

const first = Array.from({ length: 200 }, (_, i) => ({ id: 500 - i }))
const current = () => true

describe('marketplace cart page contract', () => {
  it('keeps order and permits a known complete legacy response', async () => {
    expect(await readMarketplaceCart(async () => ({ items: first.slice(0, 199) }), current)).toEqual(first.slice(0, 199))
    const read = vi.fn(async (path: string) => path.includes('&cursor=')
      ? { items: [{ id: 300 }], nextCursor: null, cartVersion: 'stable' }
      : { items: first, nextCursor: 'opaque / cursor', cartVersion: 'stable' })
    expect(await readMarketplaceCart(read, current)).toEqual([...first, { id: 300 }])
    expect(read.mock.calls.map(([path]) => path)).toEqual([
      '/api/marketplace/cart?limit=200&versioned=1',
      '/api/marketplace/cart?limit=200&versioned=1&cursor=opaque%20%2F%20cursor',
    ])
  })

  it.each([
    { items: [first[0]], nextCursor: null },
    { items: [{ id: 300 }], nextCursor: undefined },
    { items: first.map(x => ({ id: x.id - 200 })), nextCursor: 'next' },
    { items: [], nextCursor: null },
  ])('rejects an incomplete or inconsistent follow-up page', async second => {
    const read = vi.fn(async (path: string) => path.includes('&cursor=')
      ? { ...second, cartVersion: 'stable' } : { items: first, nextCursor: 'next', cartVersion: 'stable' })
    await expect(readMarketplaceCart(read, current)).rejects.toBeInstanceOf(IncompleteCartError)
    expect(read).toHaveBeenCalledTimes(2)
  })

  it.each([201, 400, 600])('restarts a changed cart and returns all %i fresh rows exactly once', async size => {
    const old = Array.from({ length: size }, (_, i) => ({ id: 900 - i, quantity: 1 }))
    const fresh = [{ ...old[size - 1], quantity: 2 }, ...old.slice(0, -1)]
    let attempt = 0
    let page = 0
    const read = vi.fn(async (path: string) => {
      if (!path.includes('&cursor=')) { attempt++; page = 0 }
      else page++
      const source = attempt === 1 && page === 0 ? old : fresh
      const end = Math.min(size, (page + 1) * 200)
      return {
        items: source.slice(page * 200, end),
        nextCursor: end === size ? null : String(end),
        cartVersion: attempt === 1 && page === 0 ? 'old' : 'fresh',
      }
    })
    expect(await readMarketplaceCart(read, current)).toEqual(fresh)
    expect(read).toHaveBeenCalledTimes(2 + Math.ceil(size / 200))
  })

  it('does not retry forever when the cart keeps changing', async () => {
    let calls = 0
    const read = vi.fn(async (path: string) => ({
      items: path.includes('&cursor=') ? [{ id: 300 }] : first,
      nextCursor: path.includes('&cursor=') ? null : 'next',
      cartVersion: String(++calls),
    }))
    await expect(readMarketplaceCart(read, current)).rejects.toBeInstanceOf(IncompleteCartError)
    expect(read).toHaveBeenCalledTimes(4)
  })

  it('rejects a multi-page response with missing version metadata', async () => {
    const read = vi.fn(async () => ({ items: first, nextCursor: 'next' }))
    await expect(readMarketplaceCart(read, current)).rejects.toBeInstanceOf(IncompleteCartError)
    expect(read).toHaveBeenCalledTimes(1)
  })

  it('does not restart a superseded read', async () => {
    let active = true
    const read = vi.fn(async (path: string) => {
      if (path.includes('&cursor=')) {
        active = false
        return { items: [{ id: 300 }], nextCursor: null, cartVersion: 'changed' }
      }
      return { items: first, nextCursor: 'next', cartVersion: 'old' }
    })
    await expect(readMarketplaceCart(read, () => active)).rejects.toBeInstanceOf(IncompleteCartError)
    expect(read).toHaveBeenCalledTimes(2)
  })

})
