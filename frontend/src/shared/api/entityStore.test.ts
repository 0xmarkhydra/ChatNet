import { expect, it, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { EntityClient, EntityStore, readSnapshot } from './entityStore'

it('reads the shared entity contract fixture', () => {
  const fixture = JSON.parse(readFileSync(new URL('../../../../testdata/entity-envelope.json', import.meta.url), 'utf8'))
  const store = new EntityStore()
  for (const step of fixture.steps) {
    if (step.action === 'apply') {
      store.applyResponse(step.payload)
    } else if (step.action === 'reject' || step.action === 'error' || step.action === 'resync') {
      expect(() => store.applyResponse(step.payload)).toThrow()
    } else {
      throw new Error('Unknown fixture action')
    }
    if (step.list !== undefined) expect(store.getList('users:friends')).toEqual(step.list)
    for (const [id, version] of Object.entries(step.rows ?? {})) {
      expect(store.get('users', Number(id))?.version ?? null).toEqual(version)
    }
    for (const [kind, rows] of Object.entries(step.objects ?? {})) {
      for (const [id, version] of Object.entries(rows as Record<string, unknown>)) {
        expect(store.get(kind, Number(id))?.version ?? null).toEqual(version)
      }
    }
    for (const [key, list] of Object.entries(step.lists ?? {})) {
      expect(store.getList(key) ?? null).toEqual(list)
    }
    for (const [key, revision] of Object.entries(step.revisions ?? {})) {
      expect(store.getRevision(key) ?? null).toEqual(revision)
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

it('keeps all live maps unchanged when a later validation rejects staged writes', () => {
  const store = new EntityStore(), notify = vi.fn(), key = 'users:friends'
  store.watch(notify)
  store.applyResponse({
    object: { users: { 1: { id: 1, version: 1 }, 2: { id: 2, version: 1 } } },
    has: { [key]: [1, 2] }, meta: { revisions: { [key]: 1 } },
  })
  const list = store.getList(key), first = store.get('users', 1), second = store.get('users', 2)
  expect(() => store.applyResponse({
    object: { users: { 1: { id: 1, version: 2 } } },
    removed: { users: [{ id: 2, version: 3 }] },
    has: { [key]: [1, 99] }, meta: { revisions: { [key]: 2 } },
  })).toThrow()
  expect(store.get('users', 1)).toBe(first)
  expect(store.get('users', 2)).toBe(second)
  expect(store.getList(key)).toBe(list)
  expect(store.getRevision(key)).toBe(1)
  expect(notify).toHaveBeenCalledTimes(1)
  store.applyResponse({
    object: { users: { 1: { id: 1, version: 2 }, 2: { id: 2, version: 2 } } },
    has: { [key]: [2, 1] }, meta: { revisions: { [key]: 2 } },
  })
  expect(store.getMany('users', [1, 2]).map(row => row?.version)).toEqual([2, 2])
  expect(store.getList(key)).toEqual([2, 1])
  expect(store.getRevision(key)).toBe(2)
  expect(notify).toHaveBeenCalledTimes(2)
})

it('retains entity and list identities and still notifies on valid no-op responses', () => {
  const store = new EntityStore(), notify = vi.fn(), key = 'users:friends'
  store.applyResponse({
    object: { users: { 1: { id: 1, version: 2 } } },
    has: { [key]: [1] }, meta: { revisions: { [key]: 2 } },
  })
  store.watch(notify)
  const row = store.get('users', 1), list = store.getList(key)
  store.applyResponse({ object: {} })
  store.applyResponse({ object: { users: { 1: { id: 1, version: 1 } } } })
  expect(store.get('users', 1)).toBe(row)
  expect(store.getList(key)).toBe(list)
  expect(store.getRevision(key)).toBe(2)
  expect(notify).toHaveBeenCalledTimes(2)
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

it('keeps unaffected list identities and filters removed IDs in order', () => {
  const store = new EntityStore()
  const object = { users: Object.fromEntries([1, 2, 3, 4, 5].map(id => [id, { id, version: 1 }])) }
  store.applyResponse({ object, has: { 'users:all': [1, 2, 3, 4, 5], 'users:other': [2, 4], 'users:removed': [1, 3, 5] } })
  const unaffected = store.getList('users:other')
  const all = store.getList('users:all')
  store.applyResponse({ object: { users: { 2: { id: 2, version: 2 } } } })
  expect(store.getList('users:all')).toBe(all)
  expect(store.getList('users:other')).toBe(unaffected)
  store.applyResponse({ removed: { users: [1, 3, 5].map(id => ({ id, version: 2 })) } })
  expect(store.getList('users:all')).toEqual([2, 4])
  expect(store.getList('users:other')).toBe(unaffected)
  expect(store.getList('users:removed')).toEqual([])
  store.applyResponse({ has: { 'users:restored': [1, 2, 3, 4, 5] } })
  expect(store.getList('users:restored')).toEqual([2, 4])
  expect(() => store.applyResponse({ has: { 'users:all': [1, 2, 99] }, object: { users: { 4: { id: 4, version: 2 } } } })).toThrow()
  expect(store.getList('users:all')).toEqual([2, 4])
  expect(store.get('users', 4)?.version).toBe(1)
})

it('rejects an in-flight response after the session store is disposed', async () => {
  const previous = new EntityStore(), next = new EntityStore()
  previous.applyResponse({ object: { users: { 1: { id: 1, version: 1 } } } })
  const notify = vi.fn()
  previous.watch(notify)
  let complete!: (value: unknown) => void
  const request = vi.fn(() => new Promise<unknown>(resolve => { complete = resolve }))
  const pending = new EntityClient(previous, request).get(1)

  previous.dispose()
  next.applyResponse({ object: { users: { 1: { id: 1, version: 7 } } } })
  complete({ object: { users: { 1: { id: 1, version: 2 } } } })
  await expect(pending).rejects.toThrow(TypeError)
  expect(previous.get('users', 1)).toBeUndefined()
  expect(next.get('users', 1)?.version).toBe(7)
  expect(notify).not.toHaveBeenCalled()
  expect(request).toHaveBeenCalledTimes(1)
})

it('keeps memberships stable during object-only updates with tombstones', () => {
  const store = new EntityStore(), key = 'users:friends'
  store.applyResponse({ object: { users: { 1: { id: 1, version: 1 }, 2: { id: 2, version: 1 } } }, has: { [key]: [1, 2] } })
  store.applyResponse({ removed: { users: [{ id: 2, version: 2 }] } })
  const list = store.getList(key), notify = vi.fn()
  store.watch(notify)
  store.applyResponse({ object: { users: { 1: { id: 1, version: 2 }, 2: { id: 2, version: 1 }, 3: { id: 3, version: 1 } } } })
  expect(store.getList(key)).toBe(list)
  expect(store.getList(key)).toEqual([1])
  expect(store.get('users', 2)).toBeUndefined()
  expect(store.get('users', 3)?.version).toBe(1)
  expect(notify).toHaveBeenCalledTimes(1)
  store.applyResponse({ changes: { [key]: { append: [3] } } })
  expect(store.getList(key)).toEqual([1, 3])
  expect(notify).toHaveBeenCalledTimes(2)
})

it('preserves rows through empty contact deltas and commits real writes atomically', () => {
  const store = new EntityStore(), key = 'contact:all'
  const object = { user: { 1: { id: 1, version: 1 } }, contact: { 1: { id: 1, version: 1, nickname: 'An' } } }
  store.applyResponse({ object, has: { [key]: [1] }, meta: { revisions: { [key]: 1 } } })
  const user = store.get('user', 1), contact = store.get('contact', 1), notify = vi.fn()
  store.watch(notify)
  const delta = { changes: { [key]: { append: [] } }, meta: { revisions: { [key]: 1 } } }
  store.applyResponse({ ...delta, object: { user: {}, contact: {} } })
  store.applyResponse({ ...delta, object })
  expect(store.get('user', 1)).toBe(user)
  expect(store.get('contact', 1)).toBe(contact)
  expect(store.getList(key)).toEqual([1])
  expect(store.getRevision(key)).toBe(1)
  expect(notify).toHaveBeenCalledTimes(2)
  expect(() => store.applyResponse({ ...delta,
    object: { user: { 1: { id: 1, version: 2 } }, contact: { 1: { id: 2, version: 2 } } },
    meta: { revisions: { [key]: 2 } },
  })).toThrow()
  expect(store.get('user', 1)).toBe(user)
  expect(store.get('contact', 1)).toBe(contact)
  expect(store.getRevision(key)).toBe(1)
  expect(notify).toHaveBeenCalledTimes(2)
  store.applyResponse({ ...delta, object: { user: {}, contact: { 1: { id: 1, version: 2, nickname: 'Binh' } } },
    meta: { revisions: { [key]: 2 } },
  })
  expect(store.get('user', 1)).toBe(user)
  expect(store.get('contact', 1)?.nickname).toBe('Binh')
  expect(store.getRevision(key)).toBe(2)
  expect(notify).toHaveBeenCalledTimes(3)
})

it('keeps validated memberships for empty and stale operations, but applies a real tombstone atomically', () => {
  const store = new EntityStore(), key = 'contact:all', other = 'contact:recent'
  store.applyResponse({ object: { contact: { 1: { id: 1, version: 2 }, 2: { id: 2, version: 2 } } }, has: { [key]: [1, 2], [other]: [2] }, meta: { revisions: { [key]: 5 } } })
  const initial = store.getList(key), otherInitial = store.getList(other), notify = vi.fn()
  store.watch(notify)
  for (const [index, op] of ['append', 'prepend', 'remove'].entries()) {
    store.applyResponse({ changes: { [key]: { [op]: [] } }, meta: { revisions: { [key]: 6 + index } } })
    expect(store.getList(key)).toBe(initial)
    expect(store.getList(other)).toBe(otherInitial)
    expect(store.getRevision(key)).toBe(6 + index)
  }
  store.applyResponse({ has: { [key]: [999] }, object: { contact: { 1: { id: 1, version: 3 } } }, removed: { contact: [{ id: 2, version: 1 }] }, meta: { revisions: { [key]: 4 } } })
  expect(store.get('contact', 1)?.version).toBe(3)
  expect(store.getList(key)).toBe(initial)
  expect(store.getList(other)).toBe(otherInitial)
  expect(store.getRevision(key)).toBe(8)
  expect(() => store.applyResponse({ changes: { [key]: { append: [2, 2] } }, meta: { revisions: { [key]: 4 } } })).toThrow()
  expect(notify).toHaveBeenCalledTimes(4)
  store.applyResponse({ changes: { [key]: { remove: [] } }, removed: { contact: [{ id: 2, version: 3 }] }, meta: { revisions: { [key]: 9 } } })
  expect(store.getList(key)).toEqual([1])
  expect(store.getList(other)).toEqual([])
  expect(store.get('contact', 2)).toBeUndefined()
  expect(store.getRevision(key)).toBe(9)
  expect(notify).toHaveBeenCalledTimes(5)
})
