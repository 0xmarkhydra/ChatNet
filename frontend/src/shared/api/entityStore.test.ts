import { expect, it, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { EntityClient, EntityStore, readSnapshot } from './entityStore'

it('reads the shared entity contract fixture', () => {
  const fixture = JSON.parse(readFileSync(new URL('../../../../testdata/entity-envelope.json', import.meta.url), 'utf8'))
  const store = new EntityStore()
  for (const step of fixture.steps) {
    if (step.action === 'apply') {
      store.applyResponse(step.payload)
      expect(store.getList('users:friends')).toEqual(step.list)
    } else if (step.action === 'reject' || step.action === 'error' || step.action === 'resync') {
      expect(() => store.applyResponse(step.payload)).toThrow()
    } else {
      throw new Error('Unknown fixture action')
    }
  }
  expect(store.get('users', 2)).toBeUndefined()
})

it('drops stale list generations and revisions atomically', () => {
  const store = new EntityStore(), key = 'users:friends'
  const old = store.beginList(key), current = store.beginList(key)
  const snapshot = {
    object: { users: { 1: { id: 1, version: 1 } } },
    has: { [key]: [1] }, meta: { revisions: { [key]: 2 } },
  }
  expect(store.applyListResponse(key, old, snapshot)).toBe(false)
  expect(store.applyListResponse(key, current, snapshot)).toBe(true)
  store.applyResponse({ changes: { [key]: { remove: [1] } }, meta: { revisions: { [key]: 1 } } })
  expect(store.getList(key)).toEqual([1])
  expect(() => store.applyResponse({ ...snapshot, meta: { revisions: { [key]: -1 } } })).toThrow()
  expect(() => store.applyResponse({ ...snapshot, schema: 'chatnet.entities.v2' })).toThrow()
  expect(store.getList(key)).toEqual([1])
})

it('supports legacy arrays and validates server order and completeness', () => {
  const rows = [{ id: 2 }, { id: 1 }]
  expect(readSnapshot(rows, 'users', 'friends')).toEqual(rows)
  const snapshot = { has: { 'users:friends': [2, 1] }, object: { users: { 1: rows[1], 2: rows[0] } } }
  expect(readSnapshot(snapshot, 'users', 'friends')).toEqual(rows)
  expect(() => readSnapshot({ ...snapshot, object: {} }, 'users', 'friends')).toThrow()
})

it('commits atomically, separates membership and deletion, rejects late results', () => {
  const store = new EntityStore(), notify = vi.fn()
  store.watch(notify)
  const key = 'users:friends'
  const object = { users: { 1: { id: 1, version: 1 }, 2: { id: 2, version: 1 } } }
  store.applyResponse({ object, has: { [key]: [1], 'users:other': [1] } })
  store.applyResponse({ changes: { [key]: { append: [1, 2] } } })
  expect(store.getList(key)).toEqual([1, 2])
  store.applyResponse({ changes: { [key]: { remove: [1] } } })
  expect(store.get('users', 1)).toEqual(object.users[1])
  expect(() => store.applyResponse({ has: { [key]: [99] }, removed: { users: [{ id: 2, version: 2 }] } })).toThrow()
  expect(notify).toHaveBeenCalledTimes(3)
  expect(store.getList(key)).toEqual([2])
  store.applyResponse({ removed: { users: [{ id: 1, version: 2 }] } })
  store.applyResponse({ object })
  expect(store.getList('users:other')).toEqual([])
  expect(store.getMany('users', [1, 2])).toEqual([undefined, object.users[2]])
  store.dispose()
  expect(() => store.applyResponse({ object })).toThrow()
})

it('applies remote writes once and never retries ambiguous failures', async () => {
  const store = new EntityStore()
  const request = vi.fn().mockResolvedValueOnce({ object: { users: { 1: { id: 1, version: 2 } } } })
    .mockRejectedValueOnce(new Error('timeout'))
  const client = new EntityClient(store, request)
  await client.update(1, { name: 'An' })
  expect(request).toHaveBeenCalledWith('update', { id: 1, data: { name: 'An' } })
  await expect(client.remove(1)).rejects.toThrow('timeout')
  expect(store.get('users', 1)?.version).toBe(2)
  store.dispose()
  await expect(client.remove(1)).rejects.toThrow()
  expect(request).toHaveBeenCalledTimes(2)
})
