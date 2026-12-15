import { describe, expect, it } from 'vitest'
import { createTravelRecovery } from './travelRecovery'
import type { TravelTrip } from '../api/travelPassport'

const trip: TravelTrip = { id: 'c97ab140-1244-4341-a238-fb9e3c79bed2', title: 'Hà Nội', destination: 'Việt Nam', startDate: '', endDate: '', shared: false, current: false, lookingForCompanion: false }
function storage() {
  const values = new Map<string, string>()
  return { values, getItem: (key: string) => values.get(key) ?? null, setItem: (key: string, value: string) => { values.set(key, value) }, removeItem: (key: string) => { values.delete(key) } }
}
describe('travel recovery journal', () => {
  it('retains draft and pending UUID across recreation; isolates accounts', () => {
    const store = storage()
    const first = createTravelRecovery(store, 1)
    expect(first.read()).toEqual({ draft: null, pending: null })
    first.write({ draft: trip, pending: { kind: 'save', trip } })
    const restored = createTravelRecovery(store, 1)
    expect(restored.read()).toEqual({ draft: trip, pending: { kind: 'save', trip } })
    expect(createTravelRecovery(store, 2).read()).toEqual({ draft: null, pending: null })
    restored.write({ draft: null, pending: null })
    expect(store.values.size).toBe(0)
  })
  it('does not overwrite a changed record from another tab', () => {
    const store = storage()
    const a = createTravelRecovery(store, 1)
    const b = createTravelRecovery(store, 1)
    a.read(); b.read()
    a.write({ draft: trip, pending: null })
    expect(() => b.write({ draft: { ...trip, title: 'Other' }, pending: null })).toThrow('another tab')
    expect(createTravelRecovery(store, 1).read().draft).toEqual(trip)
  })
  it('rejects malformed records without deleting them', () => {
    const store = storage()
    store.values.set('chatnet:travel-recovery:v1:1', '{"draft":{"id":"invalid"},"pending":null}')
    const journal = createTravelRecovery(store, 1)
    expect(() => journal.read()).toThrow()
    expect(() => journal.write({ draft: null, pending: null })).toThrow()
    expect(store.values.size).toBe(1)
  })
  it('serializes only known fields and fails closed when storage is blocked', () => {
    const store = storage()
    const journal = createTravelRecovery(store, 1)
    journal.read()
    const extended = { ...trip, token: 'not-for-storage' }
    journal.write({ draft: extended, pending: { kind: 'save', trip: extended } })
    expect([...store.values.values()].join('')).not.toContain('not-for-storage')
    const blocked = createTravelRecovery({ ...store, setItem: () => { throw new Error('quota') } }, 2)
    blocked.read()
    expect(() => blocked.write({ draft: trip, pending: null })).toThrow('quota')
  })
})
