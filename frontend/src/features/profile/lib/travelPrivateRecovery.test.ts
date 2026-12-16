import { describe, expect, it } from 'vitest'
import { createPrivateTravelJournal, makeTravelImport, clearImportedTravel, readLegacyTravel } from './travelPrivateRecovery'
function storage() {
  const map = new Map<string, string>()
  return { getItem: (key: string) => map.get(key) ?? null, setItem: (key: string, value: string) => { map.set(key, value) }, removeItem: (key: string) => { map.delete(key) } }
}
describe('private travel recovery', () => {
  it('preserves old notes until acknowledgement, retaining a stable import across reload', () => {
    const store = storage()
    store.setItem('travel:notes:alice', JSON.stringify(['first', 'second']))
    store.setItem('travel:wish:alice', JSON.stringify(['01', '01']))
    const batch = makeTravelImport(store, 'alice')!
    expect(batch.notes.map(v => v.content)).toEqual(['first', 'second'])
    expect(batch.codes).toEqual(['01'])
    const journal = createPrivateTravelJournal(store, 1)
    expect(journal.read()).toBeNull()
    journal.write(batch)
    const reopened = createPrivateTravelJournal(store, 1)
    expect(reopened.read()).toEqual(batch)
    expect(createPrivateTravelJournal(store, 2).read()).toBeNull()
    expect(readLegacyTravel(store, 'alice').notes).toHaveLength(2)
    clearImportedTravel(store, 'alice', batch)
    reopened.write(null)
    expect(readLegacyTravel(store, 'alice').notes).toEqual([])
    expect(reopened.read()).toBeNull()
  })
  it('does not erase data changed in another tab or accept malformed legacy data', () => {
    const store = storage()
    store.setItem('travel:notes:alice', JSON.stringify(['original']))
    const batch = makeTravelImport(store, 'alice')!
    store.setItem('travel:notes:alice', JSON.stringify(['new', 'original']))
    expect(() => clearImportedTravel(store, 'alice', batch)).toThrow()
    expect(readLegacyTravel(store, 'alice').notes).toEqual(['new', 'original'])
    store.setItem('travel:notes:alice', JSON.stringify([123]))
    expect(() => makeTravelImport(store, 'alice')).toThrow()
  })
  it('prevents a stale tab from clearing a newer recovery record', () => {
    const store = storage()
    const a = createPrivateTravelJournal(store, 1), b = createPrivateTravelJournal(store, 1)
    a.read(); b.read()
    a.write({ kind: 'wish', code: '01', saved: true })
    expect(() => b.write(null)).toThrow()
    expect(a.read()).toEqual({ kind: 'wish', code: '01', saved: true })
  })
})
