import { describe, expect, it, vi } from 'vitest'
import { EntityStore } from '../../../shared/api/entityStore'
import { LiveContacts } from './liveContacts'

const key = 'contact:all'
const user = (id: number, version = 1) => ({ id, version, username: `user${id}`, displayName: `User ${id}` })
const contact = (id: number, version = 1, nickname = '') => ({ id, version, nickname, note: '', favorite: false, updatedAt: '2026-12-30T00:00:00Z' })
const page = (revision: number, ids: number[], cursor?: string, append = false) => ({
  schema: 'chatnet.entities.v1',
  object: {
    user: Object.fromEntries(ids.map(id => [id, user(id)])),
    contact: Object.fromEntries(ids.map(id => [id, contact(id, revision + 1)])),
  },
  ...(append ? { changes: { [key]: { append: ids } } } : { has: { [key]: ids } }),
  meta: { revisions: { [key]: revision }, hasMore: !!cursor, nextCursor: cursor },
})

describe('live contacts', () => {
  it('loads all pages atomically and applies updates, revocation and reordering', async () => {
    const store = new EntityStore(), live = new LiveContacts(store)
    const request = vi.fn()
      .mockResolvedValueOnce(Response.json(page(4, [2], 'next')))
      .mockResolvedValueOnce(Response.json(page(4, [1], undefined, true)))
    expect(await live.sync(request, new AbortController().signal)).toBe(true)
    expect(store.getList(key)).toEqual([2, 1])
    expect(request.mock.calls[1][0]).toContain('cursor=next')
    expect(live.receive({ type: 'contacts.changed', revision: 5, entities: {
      schema: 'chatnet.entities.v1', object: { contact: { 1: contact(1, 6, 'Alias') } },
      changes: { [key]: { append: [] } }, meta: { revisions: { [key]: 5 } },
    } })).toBe(true)
    expect(live.project().metadata[1].nickname).toBe('Alias')
    expect(live.receive({ type: 'contacts.changed', revision: 6, entities: {
      schema: 'chatnet.entities.v1', object: {}, has: { [key]: [2] },
      removed: { contact: [{ id: 1, version: 7 }] }, meta: { revisions: { [key]: 6 } },
    } })).toBe(true)
    expect(live.project().friends.map(friend => friend.id)).toEqual([2])
    expect(store.get('contact', 1)).toBeUndefined()
    expect(live.receive({ type: 'contacts.resync', revision: 8 })).toBe(false)
    expect(store.getRevision(key)).toBe(6)
  })

  it('restarts expired pages and falls back only when the pilot is unavailable', async () => {
    const live = new LiveContacts(new EntityStore())
    const request = vi.fn()
      .mockResolvedValueOnce(Response.json(page(1, [1], 'old')))
      .mockResolvedValueOnce(Response.json({ code: 'CURSOR_EXPIRED' }, { status: 400 }))
      .mockResolvedValueOnce(Response.json(page(2, [2])))
    expect(await live.sync(request, new AbortController().signal)).toBe(true)
    expect(live.project().friends.map(friend => friend.id)).toEqual([2])
    const unavailable = new LiveContacts(new EntityStore())
    expect(await unavailable.sync(vi.fn().mockResolvedValue(Response.json({}, { status: 404 })), new AbortController().signal)).toBe(false)
    await expect(unavailable.sync(vi.fn().mockResolvedValue(Response.json({}, { status: 503 })), new AbortController().signal)).rejects.toThrow()
  })

  it('drops late responses after logout and reconciles a gap with a delta', async () => {
    const store = new EntityStore(), live = new LiveContacts(store)
    let complete!: (response: Response) => void
    const request = vi.fn(() => new Promise<Response>(resolve => { complete = resolve }))
    const pending = live.sync(request, new AbortController().signal)
    store.dispose()
    complete(Response.json(page(1, [1])))
    expect(await pending).toBe(false)
    expect(store.getList(key)).toBeUndefined()

    const nextStore = new EntityStore(), next = new LiveContacts(nextStore)
    const fetch = vi.fn().mockResolvedValueOnce(Response.json(page(1, [1])))
      .mockResolvedValueOnce(Response.json({ ...page(3, []), object: {}, has: undefined, changes: { [key]: { append: [] } } }))
    await next.sync(fetch, new AbortController().signal)
    expect(next.receive({ type: 'contacts.resync', revision: 3 })).toBe(false)
    await next.sync(fetch, new AbortController().signal)
    expect(nextStore.getRevision(key)).toBe(3)
    expect(fetch.mock.calls[1][0]).toContain('since=1')
  })
})

it('reports actual presence changes and preserves contact projection metadata', async () => {
  const store = new EntityStore(), live = new LiveContacts(store)
  try {
    const response = {...page(1, [1, 2]), object: {user: {1: user(1), 2: user(2)}, contact: {1: contact(1, 2, 'Alias'), 2: contact(2, 2)}}}
    expect(await live.sync(vi.fn().mockResolvedValue(Response.json(response)), new AbortController().signal)).toBe(true)
    const initial = [{id: 1, online: true}, {id: 2, online: false, offlineSince: 42}]
    expect(live.updatePresence(initial)).toBe(true)
    expect(live.updatePresence(initial.map(row => ({...row})))).toBe(false)
    expect(live.updatePresence([])).toBe(false)
    expect(live.updatePresence([{id: 1, online: 'invalid'}, {id: NaN, online: true}])).toBe(false)
    expect(live.updatePresence([{id: 2, online: false, offlineSince: 43}])).toBe(true)
    expect(live.updatePresence([{id: 2, online: false}])).toBe(true)
    expect(live.updatePresence([{id: 2, online: false}])).toBe(false)
    expect(live.updatePresence([{id: 1, online: false}, {id: 2, online: true}])).toBe(true)
    const projection = live.project()
    expect(projection.friends.map(row => [row.id, row.online])).toEqual([[1, false], [2, true]])
    expect(projection.metadata[1].nickname).toBe('Alias')
    expect(store.getRevision(key)).toBe(1)
  } finally { store.dispose() }
})

it('owns short-lived presence records without changing received event objects', async () => {
  const store = new EntityStore(), live = new LiveContacts(store)
  try {
    await live.sync(vi.fn().mockResolvedValue(Response.json(page(1, [1]))), new AbortController().signal)
    const state = Object.freeze({ online: true, offlineSince: 42 })
    expect(live.receive({ type: 'contacts.changed', revision: 2, entities: {
      schema: 'chatnet.entities.v1', object: {}, changes: { [key]: { append: [] } },
      state: { 'presence:1': state }, meta: { revisions: { [key]: 2 } },
    } })).toBe(true)
    expect(live.project().friends[0].online).toBe(true)
    expect(live.updatePresence([{ id: 1, online: false }])).toBe(true)
    expect(live.project().friends[0].online).toBe(false)
    expect(state).toEqual({ online: true, offlineSince: 42 })
    expect(store.getRevision(key)).toBe(2)
  } finally { store.dispose() }
})

it('updates only visible presence fields and shares unchanged rows', async () => {
  const store = new EntityStore(), live = new LiveContacts(store)
  try {
    await live.sync(vi.fn().mockResolvedValue(Response.json(page(1, [2, 1]))), new AbortController().signal)
    const initial = live.project()
    expect(live.projectPresence(initial.friends)).toBe(initial.friends)
    live.updatePresence([{id: 1, online: true}, {id: 99, online: true}])
    const updated = live.projectPresence(initial.friends)
    expect(updated.map(row => [row.id, row.online])).toEqual([[2, false], [1, true]])
    expect(updated[0]).toBe(initial.friends[0])
    expect(updated[1]).not.toBe(initial.friends[1])
    expect(initial.friends[1].online).toBe(false)
    expect(updated[1]).toEqual({...initial.friends[1], online: true})
    expect(live.projectPresence(updated)).toBe(updated)
    expect(store.getRevision(key)).toBe(1)
    expect(live.project().metadata).toEqual(initial.metadata)
  } finally { store.dispose() }
})

it('expires normalized presence locally without rereading durable contacts', async () => {
  const store = new EntityStore()
  let now = Date.parse('2026-12-31T00:00:00Z')
  const live = new LiveContacts(store, () => now)
  const snapshot = { ...page(1, [1]), object: { user: { 1: user(1) }, contact: { 1: contact(1, 2, 'Alias') } },
    state: { 'presence:1': { online: true, expiresAt: new Date(now + 4000).toISOString() } },
  }
  const request = vi.fn().mockResolvedValue(Response.json(snapshot))
  expect(await live.sync(request, new AbortController().signal)).toBe(true)
  const before = live.project()
  expect(before.friends[0].online).toBe(true)
  expect(live.nextPresenceExpiry()).toBe(now + 4000)
  now += 3999
  expect(live.projectPresence(before.friends)).toBe(before.friends)
  now++
  expect(live.projectPresence(before.friends)[0].online).toBe(false)
  expect(live.project().metadata[1].nickname).toBe('Alias')
  expect(store.getRevision(key)).toBe(1)
  expect(live.nextPresenceExpiry()).toBeUndefined()
  expect(request).toHaveBeenCalledTimes(1)
  store.dispose()
})

it('bounds missing and excessive presence expiry and ignores invalid timestamps', async () => {
  const store = new EntityStore()
  let now = Date.parse('2026-12-31T00:00:00Z')
  const live = new LiveContacts(store, () => now)
  const request = vi.fn().mockResolvedValue(Response.json(page(1, [1, 2, 3])))
  expect(await live.sync(request, new AbortController().signal)).toBe(true)
  expect(live.receive({ type: 'contacts.changed', revision: 2, entities: {
    schema: 'chatnet.entities.v1', object: {}, changes: { [key]: { append: [] } },
    state: {
      'presence:1': { online: true, expiresAt: new Date(now + 3600000).toISOString() },
      'presence:2': { online: true },
      'presence:3': { online: true, expiresAt: 'invalid' },
    }, meta: { revisions: { [key]: 2 } },
  } })).toBe(true)
  expect(live.project().friends.map(row => row.online)).toEqual([true, true, false])
  expect(live.nextPresenceExpiry()).toBe(now + 60000)
  now += 60000
  expect(live.project().friends.map(row => row.online)).toEqual([false, false, false])
  expect(live.updatePresence([{ id: 1, online: true }])).toBe(true)
  now += 60000
  expect(live.project().friends[0].online).toBe(false)
  expect(request).toHaveBeenCalledTimes(1)
  store.dispose()
})

it.each([
  { mode: 'abort', stoppedAt: 0 },
  { mode: 'abort', stoppedAt: 1 },
  { mode: 'abort', stoppedAt: 2 },
  { mode: 'dispose', stoppedAt: 1 },
  { mode: 'dispose', stoppedAt: 2 },
])('stops Contacts pagination on $mode after $stoppedAt reads', async ({mode, stoppedAt}) => {
  const store = new EntityStore(), live = new LiveContacts(store)
  const controller = new AbortController()
  let calls = 0
  const stop = () => mode === 'abort' ? controller.abort() : store.dispose()
  const request = vi.fn(async () => {
    calls++
    if (calls === stoppedAt) stop()
    return Response.json(page(1, [calls], calls < 3 ? `cursor${calls}` : undefined, calls > 1))
  })
  if (stoppedAt === 0) stop()
  expect(await live.sync(request, controller.signal)).toBe(false)
  expect(request).toHaveBeenCalledTimes(stoppedAt)
  expect(store.getList(key)).toBeUndefined()
})

it('does not restart an expired Contacts snapshot after cancellation', async () => {
  const store = new EntityStore(), live = new LiveContacts(store)
  const controller = new AbortController()
  const request = vi.fn()
    .mockResolvedValueOnce(Response.json(page(1, [1], 'expired')))
    .mockImplementationOnce(async () => {
      controller.abort()
      return Response.json({ code: 'CURSOR_EXPIRED' }, { status: 400 })
    })
    .mockResolvedValueOnce(Response.json(page(2, [2])))
  expect(await live.sync(request, controller.signal)).toBe(false)
  expect(request).toHaveBeenCalledTimes(2)
  expect(store.getList(key)).toBeUndefined()
})

it.each([
  { name: 'append instead of the head', pages: [page(2, [2], undefined, true)] },
  { name: 'both operations on the head', pages: [{ ...page(2, [2]), changes: { [key]: { append: [2] } } }] },
  { name: 'replacement on a continuation', pages: [page(2, [2], 'next'), page(2, [3])] },
  { name: 'both operations on a continuation', pages: [page(2, [2], 'next'), { ...page(2, [3]), changes: { [key]: { append: [3] } } }] },
  { name: 'multiple changes on a continuation', pages: [page(2, [2], 'next'), { ...page(2, [3], undefined, true), changes: { [key]: { append: [3], remove: [2] } } }] },
])('rejects $name without publishing a partial snapshot', async ({pages}) => {
  const store = new EntityStore(), live = new LiveContacts(store)
  const request = vi.fn()
  for (const envelope of pages) request.mockResolvedValueOnce(Response.json(envelope))
  await expect(live.sync(request, new AbortController().signal)).rejects.toThrow()
  expect(store.getList(key)).toBeUndefined()
  expect(store.get('contact', 2)).toBeUndefined()
  expect(request).toHaveBeenCalledTimes(pages.length)
})

it('retains the accepted snapshot when an expired delta leads to a malformed continuation', async () => {
  const store = new EntityStore(), live = new LiveContacts(store)
  await live.sync(vi.fn().mockResolvedValueOnce(Response.json(page(1, [1]))), new AbortController().signal)
  const accepted = store.getList(key)
  const request = vi.fn()
    .mockResolvedValueOnce(Response.json({ code: 'CURSOR_EXPIRED' }, { status: 400 }))
    .mockResolvedValueOnce(Response.json(page(2, [2], 'next')))
    .mockResolvedValueOnce(Response.json(page(2, [3])))
  await expect(live.sync(request, new AbortController().signal)).rejects.toThrow()
  expect(store.getList(key)).toBe(accepted)
  expect(store.getRevision(key)).toBe(1)
  expect(store.get('contact', 2)).toBeUndefined()
  expect(request).toHaveBeenCalledTimes(3)
})
