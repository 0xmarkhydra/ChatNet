import { describe, expect, it } from 'vitest'
import { loadPublicCatalogCache, savePublicCatalogCache } from './marketplaceCatalogCache'

const product = {
  id: 4, sellerId: 2, title: 'Desk', description: 'Public description',
  priceAmount: 150, priceUnit: 'VND', stock: 3, status: 'published',
}
const createStorage = () => {
  const values = new Map<string, string>()
  return {
    values,
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, val: string) => { values.set(key, val) },
  }
}

describe('public Marketplace offline catalog', () => {
  it('keeps only allowlisted public fields per account and survives a reload', () => {
    const storage = createStorage()
    expect(savePublicCatalogCache(8, [{ ...product, token: 'SECRET', buyerAddress: 'SECRET' }], storage, 1000)).toBe(true)
    const serialized = JSON.stringify([...storage.values.values()])
    expect(serialized).not.toContain('SECRET')
    expect(loadPublicCatalogCache(8, storage, 1001)?.products).toEqual([product])
    expect(loadPublicCatalogCache(9, storage, 1001)).toBeNull()
  })

  it('fails closed on tampering, corruption, schema changes and expired TTL', () => {
    const storage = createStorage()
    const key = 'chatnet:marketplace-public-catalog:v1:8'
    expect(savePublicCatalogCache(8, [product], storage, 1000)).toBe(true)
    expect(loadPublicCatalogCache(8, storage, 1000 + 24 * 60 * 60 * 1000 + 1)).toBeNull()
    storage.setItem(key, '{bad')
    expect(loadPublicCatalogCache(8, storage, 1200)).toBeNull()
    storage.setItem(key, JSON.stringify({ version: 999, accountId: 8, cachedAt: 1000, products: [product] }))
    expect(loadPublicCatalogCache(8, storage, 1200)).toBeNull()
    storage.setItem(key, JSON.stringify({ version: 1, accountId: 8, cachedAt: 1000, products: [{ ...product, status: 'draft' }] }))
    expect(loadPublicCatalogCache(8, storage, 1200)).toBeNull()
  })

  it('rejects oversized snapshots and non-public objects without overwriting a valid cache', () => {
    const storage = createStorage()
    const key = 'chatnet:marketplace-public-catalog:v1:8'
    expect(savePublicCatalogCache(8, [product], storage, 1000)).toBe(true)
    const previous = storage.getItem(key)
    expect(savePublicCatalogCache(8, Array(201).fill(product), storage, 1100)).toBe(false)
    expect(savePublicCatalogCache(8, [{ ...product, status: 'archived' }], storage, 1100)).toBe(false)
    expect(savePublicCatalogCache(8, [{ ...product, description: 'x'.repeat(3000) }], storage, 1100)).toBe(false)
    expect(storage.getItem(key)).toBe(previous)
  })

  it('does not require storage to be available to serve live API data', () => {
    const storage = {
      getItem: () => { throw new Error('blocked') },
      setItem: () => { throw new Error('blocked') },
    }
    expect(savePublicCatalogCache(8, [product], storage)).toBe(false)
    expect(loadPublicCatalogCache(8, storage)).toBeNull()
  })
})
