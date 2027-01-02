import { expect, it, vi } from 'vitest'
import { acknowledgeCheckout, checkoutCartSignature, checkoutIntentFor, releaseRejectedCheckout, resumeCheckoutIntent, UnconfirmedCheckoutError } from './checkoutIntent'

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

it('clears only the matching rejected companion record; storage errors surface', () => {
  const store = storage()
  const primary = checkoutIntentFor(11, 9, cart, { storage: store, createKey: () => 'rejectedKey123' })
  const other = checkoutIntentFor(11, 4, cart, { storage: store, createKey: () => 'otherSellerKey123' })
  expect(() => releaseRejectedCheckout({ ...primary, key: 'differentKey123' }, store)).toThrow(UnconfirmedCheckoutError)
  expect(() => releaseRejectedCheckout(primary, { ...store, removeItem: () => { throw new Error('disk unavailable') } })).toThrow('disk unavailable')
  expect(checkoutIntentFor(11, 9, cart, { storage: store, createKey: () => 'unusedKey123' })).toEqual(primary)
  releaseRejectedCheckout(primary, store)
  expect(checkoutIntentFor(11, 4, cart, { storage: store, createKey: () => 'unusedKey123' })).toEqual(other)
  expect(checkoutIntentFor(11, 9, [{ ...cart[0], quantity: 2 }, ...cart.slice(1)], { storage: store, createKey: () => 'newKey12345' }).key).toBe('newKey12345')
})

it('resumes the durable original cart only if its companion record matches', () => {
  const store = storage()
  const original = checkoutIntentFor(11, 9, cart, { storage: store, createKey: () => 'originalKey123' })
  expect(resumeCheckoutIntent(original, store)).toEqual(original)
  expect(() => resumeCheckoutIntent({ ...original, key: 'otherKey123' }, store)).toThrow(UnconfirmedCheckoutError)
  expect(() => resumeCheckoutIntent({ ...original, signature: '1:4|2:1' }, store)).toThrow(UnconfirmedCheckoutError)
  expect(resumeCheckoutIntent(original, storage())).toEqual(original)
  expect(checkoutIntentFor(11, 9, cart, { storage: store, createKey: () => 'unusedKey123' })).toEqual(original)
})
