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
