/**
 * Bounded, read-only offline snapshot for the PUBLIC Marketplace catalog.
 *
 * Never cache cart, orders, drafts, payment details, auth/session data or
 * mutation responses. Cached data is explicitly stale until GET succeeds.
 * Every item is reduced to a public field allowlist before serialization.
 */
export type PublicCatalogProduct = {
  id: number
  sellerId: number
  title: string
  description: string
  priceAmount: number
  priceUnit: string
  stock: number
  status: 'published'
}
export type PublicCatalogSnapshot = {
  products: PublicCatalogProduct[]
  cachedAt: number
}

type CacheStore = Pick<Storage, 'getItem' | 'setItem'>
const PREFIX = 'chatnet:marketplace-public-catalog:v1:'
const VERSION = 1
const MAX_ITEMS = 200
const MAX_BYTES = 150_000
const MAX_AGE_MS = 24 * 60 * 60 * 1000
const FUTURE_TOLERANCE_MS = 5 * 60 * 1000
const validID = (v: unknown): v is number => Number.isSafeInteger(v) && Number(v) > 0

function sanitize(value: unknown): PublicCatalogProduct | null {
  if (!value || typeof value !== 'object') return null
  const item = value as Partial<PublicCatalogProduct>
  if (!validID(item.id) || !validID(item.sellerId) ||
    typeof item.title !== 'string' || item.title.length > 200 ||
    typeof item.description !== 'string' || item.description.length > 2_000 ||
    typeof item.priceUnit !== 'string' || item.priceUnit.length > 12 ||
    !Number.isFinite(item.priceAmount) || Number(item.priceAmount) < 0 ||
    !Number.isSafeInteger(item.stock) || Number(item.stock) < 0 ||
    item.status !== 'published') return null
  return {
    id: item.id, sellerId: item.sellerId,
    title: item.title, description: item.description,
    priceAmount: item.priceAmount!, priceUnit: item.priceUnit,
    stock: item.stock!, status: 'published',
  }
}

export function savePublicCatalogCache(
  accountId: number, products: unknown, store: CacheStore, now = Date.now(),
): boolean {
  if (!validID(accountId) || !Number.isSafeInteger(now) || now < 0 ||
    !Array.isArray(products) || products.length > MAX_ITEMS) return false
  const clean = products.map(sanitize)
  if (clean.some(item => item === null)) return false
  const payload = JSON.stringify({ version: VERSION, accountId, cachedAt: now, products: clean })
  if (payload.length > MAX_BYTES) return false
  try {
    store.setItem(PREFIX + accountId, payload)
    return true
  } catch { return false }
}

export function loadPublicCatalogCache(
  accountId: number, store: CacheStore, now = Date.now(),
): PublicCatalogSnapshot | null {
  if (!validID(accountId) || !Number.isFinite(now)) return null
  try {
    const raw = store.getItem(PREFIX + accountId)
    if (!raw || raw.length > MAX_BYTES) return null
    const parsed: unknown = JSON.parse(raw)
    if (!parsed || typeof parsed !== 'object') return null
    const data = parsed as {
      version?: unknown; accountId?: unknown; cachedAt?: unknown; products?: unknown
    }
    if (data.version !== VERSION || data.accountId !== accountId ||
      !Number.isSafeInteger(data.cachedAt) ||
      Number(data.cachedAt) > now + FUTURE_TOLERANCE_MS ||
      now - Number(data.cachedAt) > MAX_AGE_MS ||
      !Array.isArray(data.products) || data.products.length > MAX_ITEMS) return null
    const products = data.products.map(sanitize)
    if (products.some(item => item === null)) return null
    return { products: products as PublicCatalogProduct[], cachedAt: Number(data.cachedAt) }
  } catch { return null }
}
