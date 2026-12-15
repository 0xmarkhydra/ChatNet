import { describe, expect, it, vi } from 'vitest'
import type { ApiRequest } from '../types/api'
import { createFeedCreateJournal, type FeedJournalEntry } from './feedCreateJournal'

const key = 'intent_aaaaaaaaaaaaaaaaaaaa'
const body = '{"content":"draft"}'
function setup() {
  const data = new Map<string, readonly FeedJournalEntry[]>()
  const locks = new Map<string, Promise<unknown>>()
  let time = 10_000
  let online = true
  let current = true
  let fail = false
  const port = {
    read: async (scope: string) => structuredClone(data.get(scope)),
    write: async (scope: string, rows: readonly FeedJournalEntry[]) => {
      if (fail) throw new Error('Storage failed')
      data.set(scope, structuredClone(rows))
    },
    lock<T>(scope: string, work: () => Promise<T>) {
      const previous = locks.get(scope) ?? Promise.resolve()
      const pending = previous.catch(() => undefined).then(work)
      locks.set(scope, pending)
      return pending
    },
  }
  const queue = (scope = 'server:7:session-a') => createFeedCreateJournal({
    scope, port, now: () => time, isCurrent: () => current, isOnline: () => online,
  })
  return { queue, data, advance: (ms: number) => { time += ms },
    offline: () => { online = false }, invalidate: () => { current = false }, fail: () => { fail = true } }
}
const ok = () => Response.json({ id: 42 }, { status: 201 })
const uncertain = () => Response.json({}, { status: 503 })

describe('durable Feed journal', () => {
  it('isolates scope and rejects unsupported paths, invalid bodies and conflicting keys', async () => {
    const { queue } = setup()
    const q = queue()
    await q.enqueue('/api/posts', key, body)
    await q.enqueue('/api/posts', key, body)
    expect(await q.list()).toHaveLength(1)
    for (const scope of ['server:8:session-b', 'server:7:session-b', 'other:7:session-a'])
      expect(await queue(scope).list()).toEqual([])
    await expect(q.enqueue('/api/posts', key, '{}')).rejects.toThrow('reused')
    await expect(q.enqueue('/api/posts', key + 'b', body)).rejects.toThrow('Previous')
    await expect(q.enqueue('/api/posts/42/like', key + 'b', body)).rejects.toThrow('Invalid')
    await expect(q.enqueue('/api/stories', key + 'b', '[]')).rejects.toThrow('Invalid')
  })

  it('writes uncertainty before sending and recovers exact payload after reconstruction', async () => {
    const { queue, advance, data } = setup()
    const q = queue()
    await q.enqueue('/api/posts', key, body)
    const send = vi.fn<ApiRequest>(async (_path, init) => {
      const row = data.get('server:7:session-a')![0]
      expect(row.state).toBe('unconfirmed')
      expect(new Headers(init?.headers).get('Idempotency-Key')).toBe(key)
      expect(init?.body).toBe(body)
      return uncertain()
    })
    expect((await q.submit(key, send)).status).toBe(503)
    const restored = queue()
    expect((await restored.list())[0].attempts).toBe(1)
    await expect(restored.submit(key, send)).rejects.toThrow('deferred')
    advance(1000)
    const recover = vi.fn<ApiRequest>(async (_path, init) => {
      expect(init?.body).toBe(body)
      expect(new Headers(init?.headers).get('Idempotency-Key')).toBe(key)
      return ok()
    })
    expect((await restored.submit(key, recover)).status).toBe(201)
    expect(await restored.list()).toEqual([])
    expect(send).toHaveBeenCalledOnce()
    expect(recover).toHaveBeenCalledOnce()
  })

  it('never sends offline or if write-ahead storage fails', async () => {
    const a = setup()
    const q = a.queue()
    await q.enqueue('/api/posts', key, body)
    const send = vi.fn<ApiRequest>(async () => ok())
    a.fail()
    await expect(q.submit(key, send)).rejects.toThrow('Storage failed')
    expect(send).not.toHaveBeenCalled()
    const b = setup()
    const other = b.queue()
    await other.enqueue('/api/posts', key, body)
    b.offline()
    await expect(other.submit(key, send)).rejects.toThrow('Offline')
    expect((await other.list())[0].state).toBe('queued')
    expect(send).not.toHaveBeenCalled()
  })

  it('serializes cross-instance submission and does not double-send after confirmation', async () => {
    const { queue } = setup()
    const q = queue()
    await q.enqueue('/api/posts', key, body)
    const send = vi.fn<ApiRequest>(async () => ok())
    const results = await Promise.allSettled([q.submit(key, send), queue().submit(key, send)])
    expect(results.map(r => r.status)).toEqual(['fulfilled', 'rejected'])
    expect(send).toHaveBeenCalledOnce()
  })

  it('keeps the journal if the session changes or an acknowledgement is invalid', async () => {
    const a = setup()
    const q = a.queue()
    await q.enqueue('/api/posts/42/comments', key, body)
    expect((await q.submit(key, async () => Response.json({ id: 42 }))).status).toBe(503)
    expect((await q.list())[0].state).toBe('unconfirmed')
    a.advance(1000)
    await expect(q.submit(key, async () => {
      a.invalidate()
      return Response.json({ id: 42, comments: [] })
    })).rejects.toThrow('session changed')
    expect(a.data.get('server:7:session-a')).toHaveLength(1)
  })

  it('validates story variant and preserves an uncertain original on later rejection', async () => {
    const { queue, advance } = setup()
    const q = queue()
    await q.enqueue('/api/stories', key, '{"text":"draft","background":"berry"}')
    expect((await q.submit(key, async () => ok())).status).toBe(503)
    advance(1000)
    expect((await q.submit(key, async () => Response.json({}, { status: 410 }))).status).toBe(503)
    expect((await q.list())[0].state).toBe('review')
    await expect(q.submit(key, async () => ok())).rejects.toThrow('review')
    await expect(q.discardQueued(key)).rejects.toThrow('unsent')
  })

  it('honors Retry-After and releases only first definitive validation failures', async () => {
    const { queue, advance } = setup()
    const q = queue()
    await q.enqueue('/api/posts', key, body)
    await q.submit(key, async () => Response.json({}, { status: 429, headers: { 'Retry-After': '60' } }))
    advance(1000)
    await expect(q.submit(key, async () => ok())).rejects.toThrow('deferred')
    advance(59000)
    expect((await q.submit(key, async () => ok())).status).toBe(201)
    await q.enqueue('/api/posts', key + 'b', body)
    expect((await q.submit(key + 'b', async () => Response.json({}, { status: 400 }))).status).toBe(400)
    expect(await q.list()).toEqual([])
  })

  it('caps retries and never silently clears an expired journal', async () => {
    const { queue, advance } = setup()
    const q = queue()
    await q.enqueue('/api/posts', key, body)
    const send = vi.fn<ApiRequest>(async () => uncertain())
    for (let i = 0; i < 8; i++) {
      await q.submit(key, send)
      advance(128000)
    }
    await expect(q.submit(key, send)).rejects.toThrow('review')
    expect(send).toHaveBeenCalledTimes(8)
    expect(await q.list()).toHaveLength(1)
    await q.enqueue('/api/stories', key + 'b', '{"text":"draft"}')
    advance(86400001)
    await expect(q.submit(key + 'b', send)).rejects.toThrow('review')
    await q.discardQueued(key + 'b')
    expect(await q.list()).toHaveLength(1)
  })

  it('retains the original intent until manual recovery reconciliation succeeds', async () => {
    const { queue, advance } = setup()
    const q = queue()
    await q.enqueue('/api/posts', key, body)
    await expect(q.submit(key, async () => ok(), async () => {
      throw new Error('Cache commit interrupted')
    })).rejects.toThrow('Cache commit interrupted')
    expect((await q.list())[0]).toMatchObject({ key, body, state: 'unconfirmed', attempts: 1 })
    await expect(q.enqueue('/api/posts', key + 'b', body)).rejects.toThrow('Previous')
    advance(1000)
    const reconcile = vi.fn(async (response: Response) => {
      expect(await response.json()).toEqual({ id: 42 })
    })
    const response = await q.submit(key, async () => ok(), reconcile)
    expect(await response.json()).toEqual({ id: 42 })
    expect(reconcile).toHaveBeenCalledOnce()
    expect(await q.list()).toEqual([])
  })

  it('refuses corrupt journal records without deleting them', async () => {
    const { queue, data } = setup()
    data.set('server:7:session-a', [{ key } as FeedJournalEntry])
    await expect(queue().list()).rejects.toThrow('invalid')
    expect(data.get('server:7:session-a')).toEqual([{ key }])
  })
})
