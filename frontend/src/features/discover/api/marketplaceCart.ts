const pageLimit = 200
const firstPage = '/api/marketplace/cart?limit=200&versioned=1'

export class IncompleteCartError extends Error {}

type CartPage<T> = { items: T[]; nextCursor?: string | null; cartVersion?: string }

export async function readMarketplaceCart<T extends { id: number }>(
  read: (path: string) => Promise<CartPage<T>>,
  isCurrent: () => boolean,
): Promise<T[]> {
  // Restart once when another device changes the cart during pagination.
  for (let attempt = 0; attempt < 2; attempt++) {
    const items: T[] = []
    const ids = new Set<number>()
    const cursors = new Set<string>()
    let cursor: string | undefined
    let version: string | undefined
    for (;;) {
      if (!isCurrent()) throw new IncompleteCartError()
      const page = await read(cursor ? firstPage + '&cursor=' + encodeURIComponent(cursor) : firstPage)
      if (!isCurrent() || !page || !Array.isArray(page.items) || page.items.length > pageLimit)
        throw new IncompleteCartError()
      if (page.cartVersion !== undefined && (typeof page.cartVersion !== 'string' || !page.cartVersion))
        throw new IncompleteCartError()
      if (cursor) {
        if (!page.cartVersion) throw new IncompleteCartError()
        if (page.cartVersion !== version) break
      } else {
        version = page.cartVersion
      }
      for (const item of page.items) {
        if (!item || !Number.isSafeInteger(item.id) || item.id <= 0 || ids.has(item.id))
          throw new IncompleteCartError()
        ids.add(item.id)
        items.push(item)
      }
      if (page.nextCursor === null) {
        if (cursor && page.items.length === 0) throw new IncompleteCartError()
        return items
      }
      // Older servers omit the cursor. A full legacy page may hide more lines.
      if (!cursor && page.nextCursor === undefined && page.items.length < pageLimit) return items
      if (!version || typeof page.nextCursor !== 'string' || !page.nextCursor || cursors.has(page.nextCursor) || page.items.length !== pageLimit)
        throw new IncompleteCartError()
      cursor = page.nextCursor
      cursors.add(cursor)
    }
  }
  throw new IncompleteCartError()
}
