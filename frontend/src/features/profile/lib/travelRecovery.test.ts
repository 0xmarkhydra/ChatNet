import { expect, it, vi } from 'vitest'
import { createTravelRecovery } from './travelRecovery'
import type { TravelMutation } from '../api/travelMutation'

function storage() {
  const records = new Map<string, string>()
  return { records, getItem: (key: string) => records.get(key) ?? null, setItem: (key: string, value: string) => { records.set(key, value) }, removeItem: (key: string) => { records.delete(key) } }
}
const intent: TravelMutation = { kind: 'delete', id: 'f80cf213-80a8-4fc0-979e-b791ccb96ef4' }

it('restores pending intents by account and strips extra credential fields', () => {
  const db = storage()
  const first = createTravelRecovery(db, 1)
  expect(first.read()).toBeNull()
  first.write({ ...intent, token: 'never-store' } as TravelMutation)
  expect(createTravelRecovery(db, 1).read()).toEqual(intent)
  expect(createTravelRecovery(db, 2).read()).toBeNull()
  expect(JSON.stringify([...db.records.values()])).not.toContain('never-store')
  first.write(null)
  expect(db.records.size).toBe(0)
})
it('does not overwrite a changed or invalid journal', () => {
  const db = storage()
  const first = createTravelRecovery(db, 1), second = createTravelRecovery(db, 1)
  first.read(); second.read()
  first.write(intent)
  expect(() => second.write(null)).toThrow('changed')
  const key = [...db.records.keys()][0]
  db.records.set(key, '{"kind":"delete","id":"bad"}')
  expect(() => first.read()).toThrow()
  expect(db.records.get(key)).toContain('bad')
})
it('rejects a second tab while a recovery lock is held, and fails closed without locks', async () => {
  const journal = createTravelRecovery(storage(), 1)
  const locked = vi.fn(async (_key: string, _options: unknown, callback: (lock: null) => Promise<unknown>) => callback(null))
  vi.stubGlobal('navigator', { locks: { request: locked } })
  try {
    const run = vi.fn(async () => 1)
    await expect(journal.locked(run)).rejects.toThrow('already in use')
    expect(run).not.toHaveBeenCalled()
    vi.stubGlobal('navigator', {})
    await expect(journal.locked(run)).rejects.toThrow('lock unavailable')
    expect(run).not.toHaveBeenCalled()
  } finally { vi.unstubAllGlobals() }
})
