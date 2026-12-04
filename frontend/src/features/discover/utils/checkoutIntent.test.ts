import { expect, it, vi } from 'vitest'
import { acknowledgeCheckout, checkoutCartSignature, checkoutIntentFor, UnconfirmedCheckoutError } from './checkoutIntent'

function storage() {
  const values = new Map<string, string>()
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => { values.set(key, value) },
    removeItem: (key: string) => { values.delete(key) },
  }
}
const cart = [
  { id: 2, sellerId: 9, quantity: 1 },
  { id: 1, sellerId: 9, quantity: 3 },
  { id: 8, sellerId: 4, quantity: 5 },
]

it('fingerprints a seller basket deterministically regardless of display order', () => {
  expect(checkoutCartSignature(9, cart)).toBe('1:3|2:1')
  expect(checkoutCartSignature(9, [...cart].reverse())).toBe('1:3|2:1')
  expect(checkoutCartSignature(4, cart)).toBe('8:5')
})

it('retains the SAME buyer operation key after a lost ACK and across UI reloads', () => {
  const store = storage()
  const createKey = vi.fn().mockReturnValueOnce('operationKey123').mockReturnValueOnce('operationKey456')
  const first = checkoutIntentFor(11, 9, cart, { storage: store, createKey })
  const retry = checkoutIntentFor(11, 9, [...cart].reverse(), { storage: store, createKey })
  expect(retry).toEqual(first)
  expect(createKey).toHaveBeenCalledTimes(1)
  acknowledgeCheckout(first, store)
  const next = checkoutIntentFor(11, 9, cart, { storage: store, createKey })
  expect(next.key).toBe('operationKey456')
})

it('scopes operations by account, seller and basket fingerprint', () => {
  const store = storage()
  let n = 0
  const createKey = () => `checkoutKey_${++n}_123`
  const first = checkoutIntentFor(11, 9, cart, { storage: store, createKey })
  expect(checkoutIntentFor(12, 9, cart, { storage: store, createKey }).key).not.toBe(first.key)
  expect(checkoutIntentFor(11, 4, cart, { storage: store, createKey }).key).not.toBe(first.key)
  expect(() => checkoutIntentFor(11, 9, [{ ...cart[0], quantity: 2 }, ...cart.slice(1)], { storage: store, createKey })).toThrow(UnconfirmedCheckoutError)
})

it('fails closed on corrupt stored intent and cannot clear a more recent operation', () => {
  const store = storage()
  const first = checkoutIntentFor(1, 2, cart, { storage: store, createKey: () => 'safeKey1234' })
  expect(() => checkoutIntentFor(1, 2, [{ id: 7, sellerId: 2, quantity: 1 }], { storage: store, createKey: () => 'newKey56789' })).toThrow(UnconfirmedCheckoutError)
  acknowledgeCheckout(first, store)
  const second = checkoutIntentFor(1, 2, [{ id: 7, sellerId: 2, quantity: 1 }], { storage: store, createKey: () => 'newKey56789' })
  expect(second.key).toBe('newKey56789')
})