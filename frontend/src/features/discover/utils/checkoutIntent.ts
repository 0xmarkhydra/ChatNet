/**
 * Checkout is the only verified Feed/Marketplace write with server-side
 * idempotency: backend/cmd/feed/marketplace.go has UNIQUE(buyer_id,key).
 *
 * Persist only the client operation identity, never account credentials or
 * payment details. No automatic submission/replay is performed on load.
 */
type BasketLine = { id: number; sellerId: number; quantity: number }
type CheckoutIntent = { buyerId: number; sellerId: number; signature: string; key: string }
type StorageLike = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>

const prefix = 'chatnet.checkout-intent.v1'

export class UnconfirmedCheckoutError extends Error {
  constructor() {
    super('Yêu cầu đặt hàng trước chưa được xác nhận. Hãy kiểm tra Đơn hàng và khôi phục giỏ cũ trước khi thử lại.')
    this.name = 'UnconfirmedCheckoutError'
  }
}

export function checkoutCartSignature(sellerId: number, cart: readonly BasketLine[]): string {
  return cart
    .filter(line => line.sellerId === sellerId && line.quantity > 0)
    .map(line => [line.id, line.quantity] as const)
    .sort(([left], [right]) => left - right)
    .map(([id, quantity]) => `${id}:${quantity}`)
    .join('|')
}

function storageKey(buyerId: number, sellerId: number): string {
  return `${prefix}:${buyerId}:${sellerId}`
}

export function checkoutIntentFor(
  buyerId: number,
  sellerId: number,
  cart: readonly BasketLine[],
  options: { storage?: StorageLike; createKey: () => string },
): CheckoutIntent {
  const signature = checkoutCartSignature(sellerId, cart)
  const path = storageKey(buyerId, sellerId)
  if (options.storage) {
    try {
      const saved = JSON.parse(options.storage.getItem(path) || 'null') as Partial<CheckoutIntent> | null
      if (saved?.buyerId === buyerId && saved.sellerId === sellerId &&
        typeof saved.key === 'string' && /^[A-Za-z0-9_-]{8,100}$/.test(saved.key)) {
        // A different basket after an unconfirmed checkout is NOT a new safe
        // operation: the old order might already exist without an ACK.
        if (saved.signature !== signature) throw new UnconfirmedCheckoutError()
        return saved as CheckoutIntent
      }
    } catch (error) {
      if (error instanceof UnconfirmedCheckoutError) throw error
      // Unavailable or malformed persisted state is ignored.
    }
  }
  const key = options.createKey()
  if (!/^[A-Za-z0-9_-]{8,100}$/.test(key)) throw new Error('Invalid checkout operation key')
  const intent = { buyerId, sellerId, signature, key }
  try { options.storage?.setItem(path, JSON.stringify(intent)) } catch { /* memory-only fallback */ }
  return intent
}

/** Only clear after an ACK; ambiguous failures keep the original key. */
export function acknowledgeCheckout(intent: CheckoutIntent, storage?: StorageLike): void {
  const path = storageKey(intent.buyerId, intent.sellerId)
  try {
    const saved = JSON.parse(storage?.getItem(path) || 'null') as CheckoutIntent | null
    if (saved?.key === intent.key) storage?.removeItem(path)
  } catch { /* ignore storage errors; no replay is triggered */ }
}

/** A durable checkout may resume with its original basket after the cart
 * changed. Any companion record must describe the same operation. */
export function resumeCheckoutIntent(intent: CheckoutIntent, storage: StorageLike): CheckoutIntent {
  const raw = storage.getItem(storageKey(intent.buyerId, intent.sellerId))
  if (raw === null) return intent
  const saved = JSON.parse(raw) as Partial<CheckoutIntent> | null
  if (saved?.buyerId !== intent.buyerId || saved.sellerId !== intent.sellerId ||
      saved.key !== intent.key || saved.signature !== intent.signature)
    throw new UnconfirmedCheckoutError()
  return intent
}

/** Called only for a definitive server cart rejection, inside the queue lock.
 * Unlike success cleanup, failure here must preserve the durable queue record.
 */
export function releaseRejectedCheckout(intent: CheckoutIntent, storage: StorageLike): void {
  const path = storageKey(intent.buyerId, intent.sellerId)
  const raw = storage.getItem(path)
  if (raw === null) return
  const saved = JSON.parse(raw) as Partial<CheckoutIntent> | null
  if (saved?.buyerId !== intent.buyerId || saved.sellerId !== intent.sellerId ||
      saved.key !== intent.key || saved.signature !== intent.signature)
    throw new UnconfirmedCheckoutError()
  storage.removeItem(path)
}
